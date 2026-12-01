#!/usr/bin/env bash
set -euo pipefail

: "${KUBEBUILDER_ASSETS:?Set KUBEBUILDER_ASSETS to the envtest binary directory}"
cd "$(dirname "$0")/../.."
test_dir="$(mktemp -d -t agentek-sds-failover.XXXXXXXX)"
trap 'rm -rf -- "${test_dir:?}"' EXIT
git archive HEAD api images/oldcontroller agentek/tests/periodic_leader_failover_test.go.txt | tar -x -C "$test_dir"
cp "$test_dir/agentek/tests/periodic_leader_failover_test.go.txt" "$test_dir/images/oldcontroller/pkg/controller/periodic_leader_failover_test.go"
cd "$test_dir/images/oldcontroller"
GOWORK=off SDS_RUN_ENVTEST=1 go test -race ./pkg/controller -run '^TestPeriodicLeaderRunnableFailover$' -count=1 -v -timeout=90s
