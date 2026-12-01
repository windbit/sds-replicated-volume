#!/usr/bin/env bash
set -euo pipefail

EXPECTED_BASE_ID="sha256:8ccb6e8d9c1566167ba4b2cee0783e4f9c64f2f65cfca63bfde06ea2c3bf321d"
EXPECTED_GO_VERSION="go1.27.4"
: "${BASE_CONTROLLER_IMAGE:?Set BASE_CONTROLLER_IMAGE to the local v0.9.15 controller image}"
: "${OUTPUT_CONTROLLER_IMAGE:?Set OUTPUT_CONTROLLER_IMAGE to the desired local image tag}"
GO_BIN="${GO_BIN:-go}"

cd "$(dirname "$0")/.."
if [[ "$(docker image inspect "$BASE_CONTROLLER_IMAGE" --format '{{.Id}}')" != "$EXPECTED_BASE_ID" ]]; then
  echo "Unexpected base controller image" >&2
  exit 1
fi
if [[ "$(GOTOOLCHAIN=local "$GO_BIN" env GOVERSION)" != "$EXPECTED_GO_VERSION" ]]; then
  echo "Unexpected Go compiler version" >&2
  exit 1
fi
if ! git diff --quiet HEAD -- api images/oldcontroller agentek/Dockerfile.oldcontroller agentek/build-oldcontroller.sh || ! git diff --cached --quiet -- api images/oldcontroller agentek/Dockerfile.oldcontroller agentek/build-oldcontroller.sh; then
  echo "Commit controller sources and build scripts before building" >&2
  exit 1
fi
if [[ -n "$(git ls-files --others --exclude-standard -- api images/oldcontroller agentek/Dockerfile.oldcontroller agentek/build-oldcontroller.sh)" ]]; then
  echo "Untracked controller sources or build scripts are present" >&2
  exit 1
fi

revision="$(git rev-parse HEAD)"
build_dir="$(mktemp -d -t agentek-sds-controller.XXXXXXXX)"
trap 'rm -rf -- "${build_dir:?}"' EXIT
git archive HEAD api images/oldcontroller agentek/Dockerfile.oldcontroller | tar -x -C "$build_dir"
(
  cd "$build_dir/images/oldcontroller"
  GOWORK=off GOTOOLCHAIN=local GOOS=linux GOARCH=amd64 CGO_ENABLED=0 "$GO_BIN" build -mod=readonly -p=2 -trimpath -ldflags='-s -w' -o "$build_dir/oldcontroller" ./cmd
)
docker build \
  --network=none \
  --file "$build_dir/agentek/Dockerfile.oldcontroller" \
  --build-arg "BASE_CONTROLLER_IMAGE=$BASE_CONTROLLER_IMAGE" \
  --label "org.opencontainers.image.revision=$revision" \
  --tag "$OUTPUT_CONTROLLER_IMAGE" \
  "$build_dir"
