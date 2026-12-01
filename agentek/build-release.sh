#!/usr/bin/env bash
set -euo pipefail

EXPECTED_BASE_ID="sha256:d7d3e4727897b1bd99edc7638808671cf5231929d4993bf986f5600b5b3e7278"
: "${BASE_RELEASE_IMAGE:?Set BASE_RELEASE_IMAGE to the locally available v0.9.15 release image}"
: "${BUNDLE_MODULE_IMAGE:?Set BUNDLE_MODULE_IMAGE to the tested module bundle}"
: "${OUTPUT_RELEASE_IMAGE:?Set OUTPUT_RELEASE_IMAGE to the desired local image tag}"
RELEASE_VARIANT="${RELEASE_VARIANT:-hotfix}"
case "$RELEASE_VARIANT" in
  hotfix)
    EXPECTED_BUNDLE_ID="sha256:5d0f3c49c340a364bfc5d14b3d43ba484672a0cb0843e359b6d38185847ed8b5"
    EXPECTED_BUNDLE_REVISION="1229f2cf7ad8fd234123f6ec89d13d6a75ecf7aa"
    METADATA_DIR="agentek/release"
    ;;
  rollback)
    EXPECTED_BUNDLE_ID="sha256:1a255b8cdbb190339ca66821350d68ae7929d7d73eaad1dfe2e155b657f4fb08"
    EXPECTED_BUNDLE_REVISION="1229f2cf7ad8fd234123f6ec89d13d6a75ecf7aa"
    METADATA_DIR="agentek/release-rollback"
    ;;
  *)
    echo "Unsupported release variant: $RELEASE_VARIANT" >&2
    exit 1
    ;;
esac

cd "$(dirname "$0")/.."
git show "HEAD:$METADATA_DIR/version.json" | python3 agentek/validate-release-version.py
if ! git merge-base --is-ancestor "$EXPECTED_BUNDLE_REVISION" HEAD; then
  echo "The source revision does not include the tested module bundle" >&2
  exit 1
fi
if ! git diff --quiet "$EXPECTED_BUNDLE_REVISION" HEAD -- templates files agentek/rollback-bridge agentek/Dockerfile.bundle agentek/Dockerfile.bundle.dockerignore; then
  echo "The tested module bundle is stale for the current source" >&2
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
if ! git diff --quiet HEAD -- agentek/release agentek/release-rollback || ! git diff --cached --quiet -- agentek/release agentek/release-rollback; then
  echo "Commit release metadata before building" >&2
  exit 1
fi
if [[ -n "$(git ls-files --others --exclude-standard -- agentek/release agentek/release-rollback)" ]]; then
  echo "Untracked release files are present" >&2
  exit 1
fi

build_dir="$(mktemp -d -t agentek-sds-release.XXXXXXXX)"
trap 'rm -rf -- "${build_dir:?}"' EXIT
git archive HEAD agentek/release agentek/release-rollback | tar -x -C "$build_dir"
cp "$build_dir/agentek/release/Dockerfile" "$build_dir/Dockerfile"
cp "$build_dir/$METADATA_DIR/version.json" "$build_dir/version.json"
cp "$build_dir/$METADATA_DIR/changelog.yaml" "$build_dir/changelog.yaml"
docker build \
  --file "$build_dir/Dockerfile" \
  --build-arg "BASE_RELEASE_IMAGE=$BASE_RELEASE_IMAGE" \
  --label "org.opencontainers.image.revision=$bundle_revision" \
  --tag "$OUTPUT_RELEASE_IMAGE" \
  "$build_dir"
