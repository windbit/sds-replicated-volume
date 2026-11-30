#!/usr/bin/env bash
set -euo pipefail

EXPECTED_BASE_ID="sha256:d7d3e4727897b1bd99edc7638808671cf5231929d4993bf986f5600b5b3e7278"
EXPECTED_BUNDLE_ID="sha256:b38f0ca0e3de98d0d26d005285f52a4d3c8c8ca30d2dd912e459bd0543ce9fb2"
EXPECTED_BUNDLE_REVISION="3194288efce4eeb636e5c4d1dfce1e89556f2de1"
: "${BASE_RELEASE_IMAGE:?Set BASE_RELEASE_IMAGE to the locally available v0.9.15 release image}"
: "${BUNDLE_MODULE_IMAGE:?Set BUNDLE_MODULE_IMAGE to the tested module bundle}"
: "${OUTPUT_RELEASE_IMAGE:?Set OUTPUT_RELEASE_IMAGE to the desired local image tag}"

cd "$(dirname "$0")/.."
git show HEAD:agentek/release/version.json | python3 agentek/validate-release-version.py
if ! git merge-base --is-ancestor "$EXPECTED_BUNDLE_REVISION" HEAD; then
  echo "The source revision does not include the tested module bundle" >&2
  exit 1
fi
base_id="$(docker image inspect "$BASE_RELEASE_IMAGE" --format '{{.Id}}')"
if [[ "$base_id" != "$EXPECTED_BASE_ID" ]]; then
  echo "Unexpected base release image: $base_id" >&2
  exit 1
fi
bundle_revision="$(docker image inspect "$BUNDLE_MODULE_IMAGE" --format '{{index .Config.Labels "org.opencontainers.image.revision"}}')"
bundle_id="$(docker image inspect "$BUNDLE_MODULE_IMAGE" --format '{{.Id}}')"
if [[ "$bundle_id" != "$EXPECTED_BUNDLE_ID" || "$bundle_revision" != "$EXPECTED_BUNDLE_REVISION" ]]; then
  echo "Unexpected module bundle revision: $bundle_revision" >&2
  exit 1
fi
if ! git diff --quiet HEAD -- agentek/release || ! git diff --cached --quiet -- agentek/release; then
  echo "Commit release metadata before building" >&2
  exit 1
fi
if [[ -n "$(git ls-files --others --exclude-standard -- agentek/release)" ]]; then
  echo "Untracked release files are present" >&2
  exit 1
fi

build_dir="$(mktemp -d -t agentek-sds-release.XXXXXXXX)"
trap 'rm -rf -- "${build_dir:?}"' EXIT
git archive HEAD agentek/release | tar -x -C "$build_dir" --strip-components=2
docker build \
  --file "$build_dir/Dockerfile" \
  --build-arg "BASE_RELEASE_IMAGE=$BASE_RELEASE_IMAGE" \
  --label "org.opencontainers.image.revision=$bundle_revision" \
  --tag "$OUTPUT_RELEASE_IMAGE" \
  "$build_dir"
