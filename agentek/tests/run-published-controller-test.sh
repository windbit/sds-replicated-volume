#!/usr/bin/env bash
set -euo pipefail

: "${KUBEBUILDER_ASSETS:?Set KUBEBUILDER_ASSETS to the envtest binary directory}"
cd "$(dirname "$0")/../.."
test_dir="$(mktemp -d -t agentek-sds-binary-test.XXXXXXXX)"
container_id=""
cleanup() {
  if [[ -n "$container_id" ]]; then
    docker rm -f "$container_id" >/dev/null 2>&1 || true
  fi
  rm -rf -- "${test_dir:?}"
}
trap cleanup EXIT
git archive HEAD api images/oldcontroller files/agentek-oldcontroller-image.txt \
  crds/storage.deckhouse.io_replicatedstorageclasses.yaml \
  crds/storage.deckhouse.io_replicatedstoragepools.yaml \
  agentek/tests/published_controller_integration_test.go.txt | tar -x -C "$test_dir"
image_ref="$(cat "$test_dir/files/agentek-oldcontroller-image.txt")"
if [[ ! "$image_ref" =~ ^registry\.agentek\.dev/agentek-sds-oldcontroller@sha256:[0-9a-f]{64}$ ]]; then
  echo "Invalid pinned controller image reference" >&2
  exit 1
fi
local_ref="ghcr.io/windbit/${image_ref#registry.agentek.dev/}"
docker image inspect "$local_ref" >/dev/null
container_id="$(docker create --network=none "$local_ref" /no-run)"
docker cp "$container_id:/oldcontroller" "$test_dir/oldcontroller"
expected_binary_sha="881949ab5cc12cdaf2739107d9d09785f1f93a5f996d569086e731560c0ba647"
actual_binary_sha="$(sha256sum "$test_dir/oldcontroller" | cut -d ' ' -f1)"
if [[ "$actual_binary_sha" != "$expected_binary_sha" ]]; then
  echo "Controller binary does not match the tested digest" >&2
  exit 1
fi
chmod 700 "$test_dir/oldcontroller"
mkdir "$test_dir/test-crds"
cp "$test_dir/crds/storage.deckhouse.io_replicatedstorageclasses.yaml" \
  "$test_dir/crds/storage.deckhouse.io_replicatedstoragepools.yaml" "$test_dir/test-crds/"
cp "$test_dir/agentek/tests/published_controller_integration_test.go.txt" \
  "$test_dir/images/oldcontroller/cmd/published_binary_integration_test.go"
cd "$test_dir/images/oldcontroller"
GOWORK=off SDS_TEST_BINARY="$test_dir/oldcontroller" SDS_TEST_CRDS="$test_dir/test-crds" \
  go test -race ./cmd -run '^TestPublishedBinaryWithIsolatedLinstor$' -count=1 -v -timeout=7m
