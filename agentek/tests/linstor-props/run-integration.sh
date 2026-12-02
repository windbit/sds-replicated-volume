#!/usr/bin/env bash
set -euo pipefail

: "${JAVA_HOME:?Set JAVA_HOME to a JDK compatible with LINSTOR}"
: "${LINSTOR_SOURCE:?Set LINSTOR_SOURCE to the LINSTOR 1.24.2 source directory}"
: "${LINSTOR_LIB_DIR:?Set LINSTOR_LIB_DIR to the LINSTOR runtime jar directory}"
: "${KUBEBUILDER_ASSETS:?Set KUBEBUILDER_ASSETS to the envtest binary directory}"
: "${BOUNCY_CASTLE_LIB_DIR:?Set BOUNCY_CASTLE_LIB_DIR to the Bouncy Castle jar directory}"

repo_dir="$(cd "$(dirname "$0")/../../.." && pwd)"
test_dir="$(mktemp -d -t linstor-props-integration.XXXXXXXX)"
envtest_pid=''
cleanup() {
    if [[ -n "$envtest_pid" ]]; then
        kill "$envtest_pid" 2>/dev/null || true
        wait "$envtest_pid" 2>/dev/null || true
    fi
    rm -rf -- "${test_dir:?}"
}
trap cleanup EXIT

source_path=controller/src/main/java/com/linbit/linstor/dbdrivers/PropsDbDriver.java
mkdir -p "$test_dir/$(dirname "$source_path")" "$test_dir/patched" "$test_dir/tests" "$test_dir/crds"
cp "$LINSTOR_SOURCE/$source_path" "$test_dir/$source_path"
cp "$LINSTOR_SOURCE/controller/generated-resources/com/linbit/linstor/dbcp/k8s/crd/v1_19_1/PropsContainers.yaml" "$test_dir/crds/"
patch --silent --batch -d "$test_dir" -p1 < "$repo_dir/images/linstor-server/patches/006-fix-k8s-props-persistence.patch"
"$JAVA_HOME/bin/javac" -cp "$LINSTOR_LIB_DIR/*" -d "$test_dir/patched" "$test_dir/$source_path"
"$JAVA_HOME/bin/javac" -cp "$LINSTOR_LIB_DIR/*" -d "$test_dir/tests" "$repo_dir/agentek/tests/linstor-props/PropsKubernetesIntegrationTest.java"
cp "$repo_dir/agentek/tests/linstor-props/envtest.go.txt" "$test_dir/envtest.go"
(cd "$repo_dir/images/oldcontroller" && GOWORK=off go build -o "$test_dir/envtest" "$test_dir/envtest.go")
SDS_PROPS_TEST_DIR="$test_dir" "$test_dir/envtest" > "$test_dir/envtest.log" 2>&1 &
envtest_pid=$!
for ((i = 0; i < 60; i++)); do
    [[ -f "$test_dir/ready" ]] && break
    if ! kill -0 "$envtest_pid" 2>/dev/null; then
        cat "$test_dir/envtest.log" >&2
        exit 1
    fi
    sleep 1
done
if [[ ! -f "$test_dir/ready" ]]; then
    cat "$test_dir/envtest.log" >&2
    exit 1
fi
export KUBECONFIG="$test_dir/kubeconfig"
classpath="$test_dir/tests:$LINSTOR_LIB_DIR/*:$BOUNCY_CASTLE_LIB_DIR/*"
run_test() {
    "$JAVA_HOME/bin/java" -Dkubernetes.certs.client.key.algo=EC -cp "$1" PropsKubernetesIntegrationTest "$2" "$3" | rg '^PASS:'
}
run_test "$classpath" create off
run_test "$classpath" update majority
run_test "$classpath" read off
run_test "$test_dir/patched:$classpath" update majority
run_test "$classpath" read majority
