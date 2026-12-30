#!/usr/bin/env bash
# detekt (default rules) on every tracked Kotlin file outside Binaries/, in two passes: the .kt files with type
# resolution (the classpath is what android/ resolves, detekt-classpath.init.gradle) and the .kts files without it (detekt
# 1.23.8 crashes on them with a classpath). Findings recorded in lint/detekt-baseline.xml (.kt) and
# lint/detekt-baseline-kts.xml (.kts) are not reported. detekt prints "incompatible version of Kotlin" only with --debug:
# its compiler is older than OkHttp's, and it still resolves the types (checked 2026-12-30 with a planted defect).
# Usage: ANDROID_HOME=... [GRADLE=<gradle 8.14>] scripts/lint/detekt.sh [--write-baseline]
#        (needs a JDK 17; downloads the pinned CLI jar and, through Gradle, the libraries of android/)
set -euo pipefail
write=false
[[ "${1:-}" != --write-baseline ]] || write=true
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/cyllint.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$repo"
# --input takes a comma separated list, which breaks on a comma in a path: the tracked files are copied to one folder per pass.
for kind in kt kts; do
  git ls-files -z "*.$kind" ':!Binaries' > "$work/files"
  [[ -s "$work/files" ]] || { echo "detekt: no .$kind files"; exit 1; }
  mkdir "$work/$kind"
  tar --null -T "$work/files" -cf - | tar -xf - -C "$work/$kind"
done
# Java and Gradle on Git Bash take Windows paths, and a classpath with ";".
native() { if command -v cygpath > /dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
separator=:
! command -v cygpath > /dev/null || separator=';'
mkdir "$work/cp"
"${GRADLE:-gradle}" -p "$(native "$repo/android")" --no-daemon -q -I "$(native "$repo/scripts/lint/detekt-classpath.init.gradle")" \
  -PcylDetektOut="$(native "$work/cp")" cylDetektClasspath
classpath=$(cat "$work/cp/"*.txt | tr -d '\r' | sort -u | paste -sd "$separator" -)
. "$repo/scripts/lint/fetch.sh"
fetch https://github.com/detekt/detekt/releases/download/v1.23.8/detekt-cli-1.23.8-all.jar \
  2ce2ff952e150baf28a29cda70a363b0340b3e81a55f43e51ec5edffc3d066c1 "$work/detekt.jar"
status=0
pass() { # <kind> <baseline> [<detekt option>...]
  local kind=$1 baseline=$2
  shift 2
  local options=(--input "$(native "$work/$kind")" --base-path "$(native "$work/$kind")" --baseline "$(native "$repo/lint/$baseline")" "$@")
  [[ "$write" != true ]] || options+=(--create-baseline)
  java -jar "$(native "$work/detekt.jar")" "${options[@]}" || status=$?
}
pass kt detekt-baseline.xml --classpath "$classpath" --jvm-target 17
pass kts detekt-baseline-kts.xml
[[ "$status" = 0 ]] || exit "$status"
echo "detekt: done"
