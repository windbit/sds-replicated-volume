#!/usr/bin/env bash
set -euo pipefail

EXPECTED_BASE_ID='sha256:f6fca1fc1353a8ab4c45e7e8a33364771295ad2d603d173a3a70f65912c83e12'
EXPECTED_SOURCE_REVISION='adb19ca96a07039401023410c1ea116f09929295'
: "${BASE_LINSTOR_IMAGE:?Set BASE_LINSTOR_IMAGE to the local v0.9.15 LINSTOR image}"
: "${OUTPUT_LINSTOR_IMAGE:?Set OUTPUT_LINSTOR_IMAGE to the desired local image tag}"
: "${LINSTOR_SOURCE:?Set LINSTOR_SOURCE to a LINSTOR source repository containing v1.24.2}"
: "${JAVA_HOME:?Set JAVA_HOME to a Java 11 JDK}"

cd "$(dirname "$0")/.."
if [[ "$(docker image inspect "$BASE_LINSTOR_IMAGE" --format '{{.Id}}')" != "$EXPECTED_BASE_ID" ]]; then
    echo 'Unexpected base LINSTOR image' >&2
    exit 1
fi
if [[ "$(git -C "$LINSTOR_SOURCE" rev-parse 'v1.24.2^{commit}')" != "$EXPECTED_SOURCE_REVISION" ]]; then
    echo 'Unexpected LINSTOR source revision' >&2
    exit 1
fi
if ! "$JAVA_HOME/bin/javac" -version 2>&1 | rg -q '^javac 11\.'; then
    echo 'A Java 11 JDK is required' >&2
    exit 1
fi
paths=(images/linstor-server/patches/006-fix-k8s-props-persistence.patch agentek/Dockerfile.linstor-server agentek/build-linstor-server.sh)
if ! git diff --quiet HEAD -- "${paths[@]}" || ! git diff --cached --quiet -- "${paths[@]}"; then
    echo 'Commit the patch and build scripts before building' >&2
    exit 1
fi
revision="$(git rev-parse HEAD)"
build_dir="$(mktemp -d -t agentek-linstor-server.XXXXXXXX)"
container=''
cleanup() {
    if [[ -n "$container" ]]; then docker rm "$container" >/dev/null; fi
    rm -rf -- "${build_dir:?}"
}
trap cleanup EXIT
source_path=controller/src/main/java/com/linbit/linstor/dbdrivers/PropsDbDriver.java
mkdir -p "$build_dir/$(dirname "$source_path")" "$build_dir/classes" "$build_dir/lib"
git -C "$LINSTOR_SOURCE" show "$EXPECTED_SOURCE_REVISION:$source_path" > "$build_dir/$source_path"
git archive HEAD "${paths[@]}" | tar -x -C "$build_dir"
patch --silent --batch -d "$build_dir" -p1 < "$build_dir/images/linstor-server/patches/006-fix-k8s-props-persistence.patch"
container="$(docker create --entrypoint /bin/false "$BASE_LINSTOR_IMAGE")"
docker cp "$container:/usr/share/linstor-server/lib/." "$build_dir/lib"
docker rm "$container" >/dev/null
container=''
"$JAVA_HOME/bin/javac" --release 11 -cp "$build_dir/lib/*" -d "$build_dir/classes" "$build_dir/$source_path"
python3 - "$build_dir" <<'PY'
import pathlib
import sys
import zipfile

root = pathlib.Path(sys.argv[1])
class_path = 'com/linbit/linstor/dbdrivers/PropsDbDriver.class'
new_class = (root / 'classes' / class_path).read_bytes()
with zipfile.ZipFile(root / 'lib/controller-1.24.2.jar') as source, \
        zipfile.ZipFile(root / 'controller-1.24.2.jar', 'w') as destination:
    if source.namelist().count(class_path) != 1:
        raise SystemExit('Expected exactly one PropsDbDriver class in the base jar')
    for item in source.infolist():
        destination.writestr(item, new_class if item.filename == class_path else source.read(item))
PY
docker build \
    --network=none \
    --file "$build_dir/agentek/Dockerfile.linstor-server" \
    --build-arg "BASE_LINSTOR_IMAGE=$BASE_LINSTOR_IMAGE" \
    --label "org.opencontainers.image.revision=$revision" \
    --tag "$OUTPUT_LINSTOR_IMAGE" \
    "$build_dir"
