#!/usr/bin/env bash
set -euo pipefail

EXPECTED_BASE_ID="sha256:e7e53c537ae45cca8ea11fd28c02cfe11b7151bdf8de684e14d82b7dbf74cb7d"
EXPECTED_BASE_REVISION="8484788effb0d0260a6f226dac3d6b719cb98ea8"
: "${BASE_MODULE_IMAGE:?Set BASE_MODULE_IMAGE to the locally available v0.9.15 module image}"
: "${OUTPUT_MODULE_IMAGE:?Set OUTPUT_MODULE_IMAGE to the desired local image tag}"
BUNDLE_VARIANT="${BUNDLE_VARIANT:-hotfix}"
if [[ "$BUNDLE_VARIANT" != "hotfix" && "$BUNDLE_VARIANT" != "rollback" ]]; then
  echo "Unsupported bundle variant: $BUNDLE_VARIANT" >&2
  exit 1
fi

cd "$(dirname "$0")/.."
if ! git merge-base --is-ancestor "$EXPECTED_BASE_REVISION" HEAD; then
  echo "The source revision is not based on the expected module release" >&2
  exit 1
fi
if [[ "$BUNDLE_VARIANT" == "hotfix" ]]; then
  : "${CONTROLLER_IMAGE:?Set CONTROLLER_IMAGE to the built and published controller image}"
  controller_ref="$(git show HEAD:files/agentek-oldcontroller-image.txt)"
  if [[ ! "$controller_ref" =~ ^registry\.agentek\.dev/agentek-sds-oldcontroller@sha256:[0-9a-f]{64}$ ]]; then
    echo "Invalid pinned controller image reference" >&2
    exit 1
  fi
  expected_digest="${controller_ref##*@}"
  image_references="$(docker image inspect "$CONTROLLER_IMAGE" --format '{{json .RepoDigests}}')"
  if ! python3 -c 'import json,sys; sys.exit(0 if sys.argv[1] in json.load(sys.stdin) else 1)' "ghcr.io/windbit/agentek-sds-oldcontroller@$expected_digest" <<<"$image_references"; then
    echo "Controller image does not match the published digest" >&2
    exit 1
  fi
  : "${LINSTOR_IMAGE:?Set LINSTOR_IMAGE to the built and published LINSTOR image}"
  linstor_ref="$(git show HEAD:files/agentek-linstor-server-image.txt)"
  if [[ ! "$linstor_ref" =~ ^registry\.agentek\.dev/agentek-sds-linstor-server@sha256:[0-9a-f]{64}$ ]]; then
    echo "Invalid pinned LINSTOR image reference" >&2
    exit 1
  fi
  linstor_digest="${linstor_ref##*@}"
  linstor_references="$(docker image inspect "$LINSTOR_IMAGE" --format '{{json .RepoDigests}}')"
  if ! python3 -c 'import json,sys; sys.exit(0 if sys.argv[1] in json.load(sys.stdin) else 1)' "ghcr.io/windbit/agentek-sds-linstor-server@$linstor_digest" <<<"$linstor_references"; then
    echo "LINSTOR image does not match the published digest" >&2
    exit 1
  fi
  linstor_revision="$(docker image inspect "$LINSTOR_IMAGE" --format '{{index .Config.Labels "org.opencontainers.image.revision"}}')"
  for path in images/linstor-server/patches/006-fix-k8s-props-persistence.patch agentek/Dockerfile.linstor-server agentek/build-linstor-server.sh; do
    if [[ "$(git rev-parse "$linstor_revision:$path")" != "$(git rev-parse "HEAD:$path")" ]]; then
      echo "LINSTOR image does not match the committed source" >&2
      exit 1
    fi
  done
  controller_revision="$(docker image inspect "$CONTROLLER_IMAGE" --format '{{index .Config.Labels "org.opencontainers.image.revision"}}')"
  for path in api images/oldcontroller agentek/Dockerfile.oldcontroller agentek/build-oldcontroller.sh; do
    if [[ "$(git rev-parse "$controller_revision:$path")" != "$(git rev-parse "HEAD:$path")" ]]; then
      echo "Controller image does not match the committed source" >&2
      exit 1
    fi
  done
fi
base_id="$(docker image inspect "$BASE_MODULE_IMAGE" --format '{{.Id}}')"
if [[ "$base_id" != "$EXPECTED_BASE_ID" ]]; then
  echo "Unexpected base module image: $base_id" >&2
  exit 1
fi
if ! git diff --quiet HEAD -- templates files agentek/rollback-bridge || ! git diff --cached --quiet -- templates files agentek/rollback-bridge; then
  echo "Commit template and cleaner changes before building" >&2
  exit 1
fi
if [[ -n "$(git ls-files --others --exclude-standard -- templates files agentek/rollback-bridge)" ]]; then
  echo "Untracked template or cleaner files are present" >&2
  exit 1
fi

revision="$(git rev-parse HEAD)"
build_dir="$(mktemp -d -t agentek-sds-bundle.XXXXXXXX)"
trap 'rm -rf -- "${build_dir:?}"' EXIT
git archive HEAD templates files agentek/Dockerfile.bundle agentek/Dockerfile.bundle.dockerignore agentek/rollback-bridge | tar -x -C "$build_dir"
if [[ "$BUNDLE_VARIANT" == "rollback" ]]; then
  patch --batch --forward --directory "$build_dir" -p1 < "$build_dir/agentek/rollback-bridge/daemonset.patch"
  patch --batch --reverse --directory "$build_dir" -p1 < "$build_dir/agentek/rollback-bridge/linstor-liveness.patch"
  patch --batch --reverse --directory "$build_dir" -p1 < "$build_dir/agentek/rollback-bridge/linstor-metrics.patch"
  rm -f "$build_dir/files/agentek-linstor-server-image.txt" "$build_dir/files/agentek-oldcontroller-image.txt" "$build_dir/files/linstor-leader-liveness.sh" "$build_dir/templates/linstor-controller/configmap-agentek-liveness.yaml"
fi
docker build \
  --file "$build_dir/agentek/Dockerfile.bundle" \
  --build-arg "BASE_MODULE_IMAGE=$BASE_MODULE_IMAGE" \
  --label "org.opencontainers.image.revision=$revision" \
  --tag "$OUTPUT_MODULE_IMAGE" \
  "$build_dir"
