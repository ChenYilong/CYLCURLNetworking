#!/usr/bin/env bash
# ESLint (lint/eslint/eslint.config.mjs) on every tracked .js, .mjs, .ts and .tsx file outside Binaries/; a
# warning fails too. No type information. Installs the locked versions into a temporary folder.
# Usage: scripts/lint/eslint.sh   (needs Node and npm)
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/cyllint.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$repo"
files=()
while IFS= read -r -d '' file; do files+=("$file"); done < <(git ls-files -z '*.js' '*.mjs' '*.cjs' '*.ts' '*.tsx' '*.mts' '*.cts' ':!Binaries')
[[ "${#files[@]}" -gt 0 ]] || { echo "eslint: no JavaScript or TypeScript files"; exit 0; }
cp "$repo/lint/eslint/package.json" "$repo/lint/eslint/package-lock.json" "$repo/lint/eslint/eslint.config.mjs" "$work/"
(cd "$work" && npm ci --ignore-scripts --no-audit --no-fund)
cd "$repo"
"$work/node_modules/.bin/eslint" --max-warnings 0 --config "$work/eslint.config.mjs" "${files[@]}"
echo "eslint: no findings"
