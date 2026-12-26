#!/usr/bin/env bash
# detekt (rules: its defaults and lint/detekt.yml) on every tracked Kotlin file outside Binaries/. No type resolution.
# Usage: scripts/lint/detekt.sh   (needs a JDK 17; downloads the pinned CLI jar)
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/cyllint.XXXXXX")
trap 'rm -rf "$work"' EXIT
. "$repo/scripts/lint/fetch.sh"
fetch https://github.com/detekt/detekt/releases/download/v1.23.8/detekt-cli-1.23.8-all.jar \
  2ce2ff952e150baf28a29cda70a363b0340b3e81a55f43e51ec5edffc3d066c1 "$work/detekt.jar"
cd "$repo"
java -jar "$work/detekt.jar" --build-upon-default-config --config lint/detekt.yml \
  --input "$(git ls-files '*.kt' '*.kts' ':!Binaries' | paste -sd, -)"
echo "detekt: no findings"
