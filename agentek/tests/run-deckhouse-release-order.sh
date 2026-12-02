#!/usr/bin/env bash
set -euo pipefail

EXPECTED_DECKHOUSE_REVISION='4d3254f9a196a37b99d15c8b7e87591684368df8'
: "${DECKHOUSE_SOURCE:?Set DECKHOUSE_SOURCE to the Deckhouse v1.77.8 source repository}"
GO_BIN="${GO_BIN:-go}"
repo_dir="$(cd "$(dirname "$0")/../.." && pwd)"
test_dir="$(mktemp -d -t agentek-deckhouse-release.XXXXXXXX)"
trap 'rm -rf -- "${test_dir:?}"' EXIT
if [[ "$(git -C "$DECKHOUSE_SOURCE" rev-parse 'v1.77.8^{commit}')" != "$EXPECTED_DECKHOUSE_REVISION" ]]; then
    echo 'Unexpected Deckhouse source revision' >&2
    exit 1
fi
git -C "$DECKHOUSE_SOURCE" archive "$EXPECTED_DECKHOUSE_REVISION" \
    go.mod go.sum deckhouse-controller/pkg/apis pkg/log go_lib/hooks/update \
    deckhouse-controller/pkg/controller/ctrlutils \
    deckhouse-controller/pkg/controller/module-controllers/release/controller.go \
    deckhouse-controller/pkg/releaseupdater/task_calculator.go \
    deckhouse-controller/pkg/releaseupdater/task_calculator_test.go \
    deckhouse-controller/pkg/releaseupdater/release.go | tar -x -C "$test_dir"
mkdir -p "$test_dir/deckhouse-controller/pkg/sds-release-audit"
cp "$test_dir/deckhouse-controller/pkg/releaseupdater/task_calculator.go" \
    "$test_dir/deckhouse-controller/pkg/releaseupdater/task_calculator_test.go" \
    "$test_dir/deckhouse-controller/pkg/releaseupdater/release.go" \
    "$test_dir/deckhouse-controller/pkg/sds-release-audit/"
cp "$repo_dir/agentek/tests/deckhouse_release_order_test.go.txt" "$test_dir/deckhouse-controller/pkg/sds-release-audit/sds_candidate_test.go"
cp "$repo_dir/agentek/tests/deckhouse_release_force_test.go.txt" "$test_dir/deckhouse-controller/pkg/sds-release-audit/controller_extract_test.go"
cp "$repo_dir/agentek/tests/deckhouse_release_harness.go.txt" "$test_dir/deckhouse-controller/pkg/sds-release-audit/controller_extract.go"
python3 - "$test_dir" <<'PYTHON'
from pathlib import Path
import sys

root = Path(sys.argv[1])
source = (root / 'deckhouse-controller/pkg/controller/module-controllers/release/controller.go').read_text()
output = root / 'deckhouse-controller/pkg/sds-release-audit/controller_extract.go'
with output.open('a') as result:
    for name in ('applyRelease', 'runReleaseDeploy', 'newModuleReleaseWithName'):
        prefix = 'func ' if name == 'newModuleReleaseWithName' else 'func (r *reconciler) '
        start = source.index(prefix + name + '(')
        end = source.index('\n}\n', start) + len('\n}\n')
        result.write('\n' + source[start:end].replace('releaseUpdater.', ''))
PYTHON
cd "$test_dir"
GOWORK=off GOTOOLCHAIN=local GOMAXPROCS=1 GOGC=30 GOFLAGS='-p=1' "$GO_BIN" test \
    ./deckhouse-controller/pkg/sds-release-audit \
    -run 'TestForcedDowngradeControllerTransition|TestSDSSourceSwitchAndForcedDowngrade|TestSDSForkAndOfficialPatchReleaseOrder|TestTaskCalculator_CalculatePendingReleaseTask/deployed_release_greater_than_pending' \
    -count=1 -v -timeout=5m
