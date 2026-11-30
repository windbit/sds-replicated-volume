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
if [[ "$BUNDLE_VARIANT" == "hotfix" ]] && ! git diff --quiet "$EXPECTED_BASE_REVISION" HEAD -- images/oldcontroller; then
  echo "The hotfix bundle reuses the upstream controller image and cannot include controller source changes" >&2
  exit 1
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
fi
docker build \
  --file "$build_dir/agentek/Dockerfile.bundle" \
  --build-arg "BASE_MODULE_IMAGE=$BASE_MODULE_IMAGE" \
  --label "org.opencontainers.image.revision=$revision" \
  --tag "$OUTPUT_MODULE_IMAGE" \
  "$build_dir"
