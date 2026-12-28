#!/usr/bin/env bash
# Full CodeGraph rebuild of this repository: the root and every platform folder, each with an index of its own.
# A folder without an index is initialised, a folder with one is rebuilt from scratch. All indexes are kept out of git
# (--local-only). Binaries/ and docs/ get no index and are excluded from the root one by a local codegraph.json.
# Warnings of `codegraph status --strict` are not failures: it also warns about files that hold no symbols by nature
# (an empty bridging header), while the index is up to date.
# Usage: scripts/codegraph-reindex.sh [<repository path>]   (default: the clone this script is in)
# Needs the codegraph CLI on PATH. Exits 1 when any folder fails; the other folders still run.
set -u

fail() {
  local message=$1
  echo "codegraph-reindex.sh: $message" >&2
  exit 1
}

# Keep Binaries/ and docs/ out of the root index: CodeGraph reads "exclude" from codegraph.json in the root. A file
# that is already there is left alone. A new one stays, because `codegraph sync` reads it too.
exclude_folders() {
  local repo=$1 config="$1/codegraph.json" ignore
  if [[ -e "$config" ]]; then
    echo "codegraph-reindex.sh: codegraph.json is already there and is used as it is"
    return 0
  fi
  ignore=$(git -C "$repo" rev-parse --git-path info/exclude) || return 1
  case "$ignore" in
    /* | ?:*) ;;
    *) ignore="$repo/$ignore" ;;
  esac
  mkdir -p "$(dirname "$ignore")" || return 1
  if ! grep -qxF '/codegraph.json' "$ignore" 2>/dev/null; then
    printf '\n/codegraph.json\n' >>"$ignore" || return 1
  fi
  printf '{\n  "exclude": ["/Binaries/", "/docs/"]\n}\n' >"$config" || return 1
  return 0
}

# One folder: initialise or rebuild its index, then print its status.
reindex() {
  local dir=$1
  if [[ -f "$dir/.codegraph/codegraph.db" ]]; then
    # init on an initialised folder only makes its .codegraph/ local-only; index does the rebuild.
    codegraph init --local-only --yes "$dir" </dev/null && codegraph index "$dir" </dev/null || return 1
  else
    codegraph init --local-only --yes "$dir" </dev/null || return 1
  fi
  # Without its own database, status would answer for the index of a parent folder.
  [[ -f "$dir/.codegraph/codegraph.db" ]] || return 1
  codegraph status "$dir" </dev/null || return 1
  return 0
}

command -v codegraph >/dev/null 2>&1 || fail "codegraph is not on PATH"
repo=${1:-"$(dirname "$0")/.."}
repo=$(cd "$repo" && pwd) || fail "not a folder: ${1:-}"
[[ -e "$repo/.git" ]] || fail "not a repository root: $repo"
exclude_folders "$repo" || fail "cannot write codegraph.json or the local exclude file in $repo"

failed=""
for dir in "$repo" "$repo/ios" "$repo/android" "$repo"/packages/*/ "$repo/scripts" "$repo/CYLCURLNetworkingDemo"; do
  dir=${dir%/}
  name=${dir#"$repo"/}
  [[ "$dir" != "$repo" ]] || name="(root)"
  if [[ ! -d "$dir" ]]; then
    echo "=== $name: not there, skipped"
    continue
  fi
  echo "=== $name"
  if ! reindex "$dir"; then
    echo "=== $name: FAILED" >&2
    failed="$failed $name"
  fi
done

[[ -z "$failed" ]] || fail "failed:$failed"
echo "codegraph-reindex.sh: all folders done"
