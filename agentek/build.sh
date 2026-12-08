#!/usr/bin/env bash
# Собирает релиз форка поверх апстримного v0.9.19: два пересобранных образа, бандл и release-образ.
# Вход: VERSION (vX.Y.Z), GO_BIN, JAVA_HOME (JDK 11), LINSTOR_SOURCE (клон linstor-server с тегом v1.24.2).
# VARIANT=rollback собирает бандл форка с апстримными образами linstor-server и oldcontroller (метаданные — agentek/release-rollback).
# PUSH=1 публикует образы в $REPO (по умолчанию ghcr.io/windbit); без него только локальная сборка.
set -euo pipefail
shopt -s inherit_errexit

UPSTREAM=registry.deckhouse.ru/deckhouse/ce/modules/sds-replicated-volume
BASE_BUNDLE="$UPSTREAM@sha256:b695e8faebb0706ad79943a3ed8c617cb653f011966ea19b08ca73aeed83c2e8"
BASE_RELEASE="$UPSTREAM/release@sha256:f42f30ac9b4360e6dcfb0ef608f83749adee985f44c57811fbc8306cb472a65d"
BASE_LINSTOR="$UPSTREAM@sha256:4bf2bfdc75cb1288c2c5909ef208b693f115f8cd706bdf61a90feb3c0a92768c"
BASE_CONTROLLER="$UPSTREAM@sha256:83e9e14f1c0fa8e1a597e9d7e9d136dca50b8260a3b5347e2a2da484b32a4be0"
UPSTREAM_TAG=v0.9.19
LINSTOR_REVISION=adb19ca96a07039401023410c1ea116f09929295
GO_VERSION=go1.27.4
PULL_REGISTRY=registry.agentek.dev

: "${VERSION:?Set VERSION, e.g. v0.9.20}"
VARIANT="${VARIANT:-fix}"
REPO="${REPO:-ghcr.io/windbit}"
PUSH="${PUSH:-0}"
case "$VARIANT" in
  fix) METADATA_DIR=agentek/release ;;
  rollback) METADATA_DIR=agentek/release-rollback ;;
  *) echo "Unsupported VARIANT: $VARIANT" >&2; exit 1 ;;
esac
if [[ "$VARIANT" == fix ]]; then
  : "${GO_BIN:?Set GO_BIN to a $GO_VERSION toolchain}"
  : "${JAVA_HOME:?Set JAVA_HOME to a JDK 11}"
  : "${LINSTOR_SOURCE:?Set LINSTOR_SOURCE to a linstor-server clone}"
fi

cd "$(dirname "$0")/.."
[[ -z "$(git status --porcelain)" ]] || { echo "Working tree is dirty; commit before building" >&2; exit 1; }
git merge-base --is-ancestor "$UPSTREAM_TAG" HEAD || { echo "HEAD is not based on $UPSTREAM_TAG" >&2; exit 1; }
if [[ "$VARIANT" == fix ]]; then
  [[ "$(GOTOOLCHAIN=local "$GO_BIN" env GOVERSION)" == "$GO_VERSION" ]] || { echo "Go $GO_VERSION is required" >&2; exit 1; }
  "$JAVA_HOME/bin/javac" -version 2>&1 | grep -q '^javac 11\.' || { echo "JDK 11 is required" >&2; exit 1; }
  [[ "$(git -C "$LINSTOR_SOURCE" rev-parse 'v1.24.2^{commit}')" == "$LINSTOR_REVISION" ]] || { echo "Unexpected LINSTOR source" >&2; exit 1; }
fi
grep -q "\"version\": \"$VERSION\"" "$METADATA_DIR/version.json" || { echo "$METADATA_DIR/version.json is not $VERSION" >&2; exit 1; }

revision="$(git rev-parse HEAD)"
short="$(git rev-parse --short=12 HEAD)"
work="$(mktemp -d -t agentek-sds-build.XXXXXXXX)"
trap 'rm -rf -- "${work:?}"' EXIT

# Печатает pull-ссылку образа через зеркало: ghcr.io/windbit/<repo> → registry.agentek.dev/<repo>.
publish() {
  local image="$1"
  if [[ "$PUSH" != 1 ]]; then
    echo "$PULL_REGISTRY/${image#"$REPO"/} (not pushed)"
    return
  fi
  docker push -q "$image" >&2
  local digest
  digest="$(docker inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$image" | grep "^${image%:*}@" | head -1)"
  [[ -n "$digest" ]] || { echo "No registry digest for $image" >&2; exit 1; }
  echo "$PULL_REGISTRY/${digest#"$REPO"/}"
}

if [[ "$VARIANT" == fix ]]; then
  echo "Building oldcontroller" >&2
  git archive HEAD api images/oldcontroller | tar -x -C "$work"
  (cd "$work/images/oldcontroller" && GOWORK=off GOTOOLCHAIN=local GOOS=linux GOARCH=amd64 CGO_ENABLED=0 \
    "$GO_BIN" build -mod=readonly -trimpath -ldflags='-s -w' -o "$work/oldcontroller" ./cmd)
  controller_image="$REPO/agentek-sds-oldcontroller:$short"
  docker build -q --network=none -f agentek/Dockerfile.oldcontroller --build-arg "BASE=$BASE_CONTROLLER" \
    --label "org.opencontainers.image.revision=$revision" -t "$controller_image" "$work" >&2

  echo "Building linstor-server" >&2
  props=controller/src/main/java/com/linbit/linstor/dbdrivers/PropsDbDriver.java
  mkdir -p "$work/linstor/$(dirname "$props")" "$work/linstor/lib" "$work/linstor/classes"
  git -C "$LINSTOR_SOURCE" show "$LINSTOR_REVISION:$props" > "$work/linstor/$props"
  patch --silent --batch -d "$work/linstor" -p1 < images/linstor-server/patches/006-fix-k8s-props-persistence.patch
  container="$(docker create --entrypoint /bin/false "$BASE_LINSTOR")"
  docker cp "$container:/usr/share/linstor-server/lib/." "$work/linstor/lib"
  docker rm "$container" >/dev/null
  "$JAVA_HOME/bin/javac" --release 11 -cp "$work/linstor/lib/*" -d "$work/linstor/classes" "$work/linstor/$props"
  python3 agentek/replace-jar-class.py "$work/linstor/lib/controller-1.24.2.jar" "$work/linstor/classes" \
    com/linbit/linstor/dbdrivers/PropsDbDriver.class "$work/linstor/controller-1.24.2.jar"
  mkdir -p "$work/linstor-image"
  mv "$work/linstor/controller-1.24.2.jar" "$work/linstor-image/"
  cp images/linstor-server/liveness.sh images/linstor-server/cleaner.py "$work/linstor-image/"
  linstor_image="$REPO/agentek-sds-linstor-server:$short"
  docker build -q --network=none -f agentek/Dockerfile.linstor-server --build-arg "BASE=$BASE_LINSTOR" \
    --label "org.opencontainers.image.revision=$revision" -t "$linstor_image" "$work/linstor-image" >&2

  controller_ref="$(publish "$controller_image")"
  linstor_ref="$(publish "$linstor_image")"
else
  controller_ref="$BASE_CONTROLLER"
  linstor_ref="$BASE_LINSTOR"
fi

echo "Building module bundle" >&2
mkdir -p "$work/bundle"
git archive HEAD templates | tar -x -C "$work/bundle"
mkdir -p "$work/bundle/files"
echo "$controller_ref" > "$work/bundle/files/agentek-oldcontroller-image.txt"
echo "$linstor_ref" > "$work/bundle/files/agentek-linstor-server-image.txt"
bundle_image="$REPO/agentek-modules/sds-replicated-volume:$VERSION"
docker build -q -f agentek/Dockerfile.bundle --build-arg "BASE=$BASE_BUNDLE" \
  --label "org.opencontainers.image.revision=$revision" -t "$bundle_image" "$work/bundle" >&2

echo "Building release" >&2
mkdir -p "$work/release"
cp "$METADATA_DIR/version.json" "$METADATA_DIR/changelog.yaml" "$work/release/"
release_image="$REPO/agentek-modules/sds-replicated-volume/release:$VERSION"
docker build -q -f agentek/Dockerfile.release --build-arg "BASE=$BASE_RELEASE" \
  --label "org.opencontainers.image.revision=$revision" -t "$release_image" "$work/release" >&2

bundle_ref="$(publish "$bundle_image")"
release_ref="$(publish "$release_image")"
printf 'oldcontroller  %s\nlinstor-server %s\nbundle         %s\nrelease        %s\n' \
  "$controller_ref" "$linstor_ref" "$bundle_ref" "$release_ref"
