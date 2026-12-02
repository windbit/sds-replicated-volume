#!/usr/bin/env bash
set -euo pipefail

: "${JAVA_HOME:?Set JAVA_HOME to a JDK compatible with LINSTOR}"
: "${LINSTOR_SOURCE:?Set LINSTOR_SOURCE to the LINSTOR 1.24.2 source directory}"
: "${LINSTOR_LIB_DIR:?Set LINSTOR_LIB_DIR to the LINSTOR runtime jar directory}"

repo_dir="$(cd "$(dirname "$0")/../../.." && pwd)"
test_dir="$(mktemp -d -t linstor-props-test.XXXXXXXX)"
trap 'rm -rf -- "${test_dir:?}"' EXIT
source_path=controller/src/main/java/com/linbit/linstor/dbdrivers/PropsDbDriver.java
mkdir -p "$test_dir/$(dirname "$source_path")" "$test_dir/patched" "$test_dir/tests"
cp "$LINSTOR_SOURCE/$source_path" "$test_dir/$source_path"
patch --silent --batch -d "$test_dir" -p1 < "$repo_dir/images/linstor-server/patches/006-fix-k8s-props-persistence.patch"
"$JAVA_HOME/bin/javac" -cp "$LINSTOR_LIB_DIR/*" -d "$test_dir/patched" "$test_dir/$source_path"
"$JAVA_HOME/bin/javac" -cp "$LINSTOR_LIB_DIR/*" -d "$test_dir/tests" "$repo_dir/agentek/tests/linstor-props/PropsPersistenceTest.java"
if "$JAVA_HOME/bin/java" -cp "$test_dir/tests:$LINSTOR_LIB_DIR/*" PropsPersistenceTest > "$test_dir/original.log" 2>&1; then
    printf '%s\n' 'Original runtime unexpectedly passed the regression test' >&2
    exit 1
fi
if ! rg -q 'Kubernetes CRD value: expected majority, got off' "$test_dir/original.log"; then
    cat "$test_dir/original.log" >&2
    exit 1
fi
printf '%s\n' 'PASS: original runtime reproduces stale CRD value'
"$JAVA_HOME/bin/java" -cp "$test_dir/patched:$test_dir/tests:$LINSTOR_LIB_DIR/*" PropsPersistenceTest
