#!/bin/bash
# Copies one release to the Swift mirror, or says that it is there already. Run by publish-registries.yml.
# Usage: scripts/release/mirror.sh <tag X.Y.Z>     from a clone of this repository (a shallow one is enough)
# Green: the mirror was synced and tagged, or it has the tag and its commit names the release commit. Red: the mirror has
# the tag for another commit, origin/master is not the release commit (the mirror copies master, so this runs directly
# after `run.sh publish`), or sync-spm-mirror.sh refuses the source. No tag is ever moved.
# Env: CYL_MIRROR_URL (default: the real mirror; a local bare repository for a dry run), CYL_MIRROR_TOKEN (passed on to
# sync-spm-mirror.sh), and a git identity (GIT_AUTHOR_* / GIT_COMMITTER_* on a runner).
set -euo pipefail
tag=${1:?release tag, for example 1.101.2}
[[ $tag =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "not a version tag: $tag"; exit 1; }
cd "$(dirname "$0")/../.."
url=${CYL_MIRROR_URL:-https://github.com/ChenYilong/CYLCURLNetworking-Swift.git}
# Only a shallow clone fetches shallow: --depth would turn a full clone into a shallow one.
depth=
[[ $(git rev-parse --is-shallow-repository) = false ]] || depth=--depth=1
# Forced into the local ref only: a checkout of a tag may hold it without its tag object, and a later fetch then fails.
git fetch -q ${depth:+"$depth"} --no-tags origin "+refs/tags/$tag:refs/tags/$tag"
sha=$(git rev-parse "refs/tags/$tag^{commit}")

there=$(git ls-remote --tags "$url" "refs/tags/$tag")
if [[ -n "$there" ]]; then
  work=$(mktemp -d "${TMPDIR:-/tmp}/cyl-mirror-tag.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  git init -q --bare "$work"
  git -C "$work" fetch -q --depth=1 "$url" "refs/tags/$tag"
  message=$(git -C "$work" log -1 --format=%B FETCH_HEAD)
  if [[ "$message" = *"CYLCURLNetworking@$sha "* ]]; then echo "already there: the mirror tag $tag is for $sha"; exit 0; fi
  echo "error: the mirror already has tag $tag for another commit than $sha:"
  echo "$message"
  exit 1
fi

git fetch -q ${depth:+"$depth"} --no-tags origin +refs/heads/master:refs/remotes/origin/master
master=$(git rev-parse origin/master)
if [[ "$master" != "$sha" ]]; then
  echo "error: origin/master is $master, not $sha (tag $tag): the mirror copies master, so this must run directly after"
  echo "publish, before anything else is merged. Nothing was pushed."
  exit 1
fi
CYL_MIRROR_TAG=$tag scripts/sync-spm-mirror.sh master
