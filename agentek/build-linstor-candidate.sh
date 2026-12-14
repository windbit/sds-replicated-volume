#!/usr/bin/env bash
set -euo pipefail

LINSTOR_VERSION=1.32.1
BASE_IMAGE=registry.deckhouse.ru/deckhouse/ce/modules/sds-replicated-volume@sha256:4bf2bfdc75cb1288c2c5909ef208b693f115f8cd706bdf61a90feb3c0a92768c
OUTPUT_IMAGE=agentek-sds-linstor-server:1.32.1-candidate

if [[ $# != 1 ]]; then
  echo "Usage: $0 <directory containing patched ALT Linux LINSTOR RPMs>" >&2
  exit 2
fi

script_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
packages=(linstor-common linstor-controller linstor-satellite)
shopt -s nullglob
rpms=()
for package in "${packages[@]}"; do
  matches=("$1/$package-$LINSTOR_VERSION-"*.noarch.rpm)
  if [[ ${#matches[@]} != 1 || ! -f "${matches[0]}" ]]; then
    echo "Expected one $package-$LINSTOR_VERSION noarch RPM in $1" >&2
    exit 2
  fi
  rpms+=("${matches[0]}")
done

context="$(realpath -- "$(mktemp -d -t agentek-linstor-candidate.XXXXXXXX)")"
cleanup() {
  if [[ -d "$context" && "$(realpath -- "$context")" == "$context" && ${context##*/} == agentek-linstor-candidate.???????? ]]; then
    rm -rf -- "$context"
  fi
}
trap cleanup EXIT
mkdir "$context/packages"
cp -- "${rpms[@]}" "$context/packages/"
cp -- "$script_dir/../images/linstor-server/liveness.sh" "$context/liveness.sh"
cp -- "$script_dir/../images/linstor-server/cleaner.py" "$context/cleaner.py"
docker build --network=none --platform=linux/amd64 \
  --file "$script_dir/Dockerfile.linstor-candidate" \
  --build-arg "BASE=$BASE_IMAGE" --build-arg "LINSTOR_VERSION=$LINSTOR_VERSION" \
  --tag "$OUTPUT_IMAGE" "$context"
