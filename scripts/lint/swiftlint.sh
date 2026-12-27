#!/usr/bin/env bash
# SwiftLint (default rules) on every tracked Swift file outside Binaries/; a warning fails too. Findings recorded in
# lint/swiftlint-baseline.json are not reported.
# Usage: scripts/lint/swiftlint.sh [--write-baseline]   (macOS; downloads the pinned portable binary)
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/cyllint.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$repo"
files=()
while IFS= read -r -d '' file; do files+=("$file"); done < <(git ls-files -z '*.swift' ':!Binaries')
[[ "${#files[@]}" -gt 0 ]] || { echo "swiftlint: no Swift files"; exit 0; }
. "$repo/scripts/lint/fetch.sh"
fetch https://github.com/realm/SwiftLint/releases/download/0.65.1/portable_swiftlint.zip \
  c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0 "$work/swiftlint.zip"
unzip -q "$work/swiftlint.zip" swiftlint -d "$work"
if [[ "${1:-}" = --write-baseline ]]; then
  # Writing the baseline is not a lint run: exit status 2 (serious findings) is expected, any other failure is not.
  # The old file is replaced only by a file that was written.
  status=0
  "$work/swiftlint" lint --no-cache --quiet --write-baseline "$work/baseline.json" "${files[@]}" > /dev/null || status=$?
  if { [[ "$status" -ne 0 ]] && [[ "$status" -ne 2 ]]; } || [[ ! -s "$work/baseline.json" ]]; then
    echo "swiftlint: the baseline was not written (exit status $status)" >&2
    exit 1
  fi
  mv "$work/baseline.json" lint/swiftlint-baseline.json
  exit 0
fi
"$work/swiftlint" lint --strict --no-cache --baseline lint/swiftlint-baseline.json "${files[@]}"
