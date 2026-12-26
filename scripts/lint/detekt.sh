#!/usr/bin/env bash
# detekt (default rules) on every tracked Kotlin file outside Binaries/. No type resolution. Findings recorded in
# lint/detekt-baseline.xml are not reported.
# Usage: scripts/lint/detekt.sh [--write-baseline]   (needs a JDK 17; downloads the pinned CLI jar)
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/cyllint.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$repo"
git ls-files -z '*.kt' '*.kts' ':!Binaries' > "$work/files"
[[ -s "$work/files" ]] || { echo "detekt: no Kotlin files"; exit 0; }
# --input takes a comma separated list, which breaks on a comma in a path: the tracked files are copied to one folder.
mkdir "$work/src"
tar --null -T "$work/files" -cf - | tar -xf - -C "$work/src"
. "$repo/scripts/lint/fetch.sh"
fetch https://github.com/detekt/detekt/releases/download/v1.23.8/detekt-cli-1.23.8-all.jar \
  2ce2ff952e150baf28a29cda70a363b0340b3e81a55f43e51ec5edffc3d066c1 "$work/detekt.jar"
options=(--input "$work/src" --base-path "$work/src" --baseline "$repo/lint/detekt-baseline.xml")
[[ "${1:-}" != --write-baseline ]] || options+=(--create-baseline)
java -jar "$work/detekt.jar" "${options[@]}"
echo "detekt: done"
