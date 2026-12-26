#!/usr/bin/env bash
# SwiftLint (rules: lint/swiftlint.yml) on every tracked Swift file outside Binaries/; a warning fails too.
# Usage: scripts/lint/swiftlint.sh   (macOS; downloads the pinned portable binary)
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/cyllint.XXXXXX")
trap 'rm -rf "$work"' EXIT
. "$repo/scripts/lint/fetch.sh"
fetch https://github.com/realm/SwiftLint/releases/download/0.65.1/portable_swiftlint.zip \
  c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0 "$work/swiftlint.zip"
unzip -q "$work/swiftlint.zip" swiftlint -d "$work"
cd "$repo"
git ls-files -z '*.swift' ':!Binaries' | xargs -0 "$work/swiftlint" lint --strict --no-cache --config lint/swiftlint.yml
