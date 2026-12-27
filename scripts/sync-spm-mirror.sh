#!/bin/bash
# Usage: scripts/sync-spm-mirror.sh [<branch>]     e.g. scripts/sync-spm-mirror.sh master
#
# Copies the Swift Package files of a PUSHED branch into the same-named branch of the source mirror
# ChenYilong/CYLCURLNetworking-Swift: Package.swift, LICENSE, ios/Sources, ios/Tests, Binaries/ios, and skills/ (from
# docs/instructions/skills/) and .claude-plugin/ when the commit has them. The mirror's README.md is written from scripts/spm-mirror-README.md
# (@SHA@ and @BRANCH@ are filled in). Everything in the mirror except .git is REPLACED, so never edit the mirror by hand.
# Never forces a push; the branch must already be on origin; the mirror commit message records the source commit.
# Env: CYL_MIRROR_URL (default: the real mirror; set it inline to a local bare repository for a dry run),
#      CYL_MIRROR_TOKEN (contents: write on the mirror only; goes into a header, never into a URL or the log),
#      CYL_MIRROR_BRANCH (mirror branch to write; default: the source branch name),
#      CYL_MIRROR_TAG (also tag the mirror commit; the source must have the same tag on the copied commit, and an
#      existing mirror tag is an error: tags are never moved).
# Every sync fails unless every file bump.py versions, plugin.json and the skill carry the code version.
set -euo pipefail

BRANCH="${1:-$(git rev-parse --abbrev-ref HEAD)}"
MIRROR_URL="${CYL_MIRROR_URL:-https://github.com/ChenYilong/CYLCURLNetworking-Swift.git}"
TAG="${CYL_MIRROR_TAG:-}"
DEST="${CYL_MIRROR_BRANCH:-$BRANCH}"
cd "$(dirname "$0")/.."
GIT=(git -c http.version=HTTP/1.1)
MGIT=("${GIT[@]}")
if [[ -n "${CYL_MIRROR_TOKEN:-}" ]]; then
    MGIT+=(-c "http.extraheader=Authorization: Basic $(printf 'x-access-token:%s' "$CYL_MIRROR_TOKEN" | base64 | tr -d '\n')")
fi

"${GIT[@]}" fetch -q origin "$BRANCH"
SHA="$(git rev-parse "origin/$BRANCH")"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cyl-mirror.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/archive" "$WORK/mirror"

PATHS=(Package.swift LICENSE ios/Sources ios/Tests Binaries/ios third-party-licenses)
# The mirror keeps the skills in skills/; commits from before the move have them there too.
SKILLS=skills
if git cat-file -e "$SHA:docs/instructions/skills" 2> /dev/null; then SKILLS=docs/instructions/skills; fi
for extra in "$SKILLS" .claude-plugin; do
    if git cat-file -e "$SHA:$extra" 2> /dev/null; then PATHS+=("$extra"); fi
done
git archive "$SHA" "${PATHS[@]}" | tar -x -C "$WORK/archive"
if [[ "$SKILLS" != skills ]]; then
    mv "$WORK/archive/$SKILLS" "$WORK/archive/skills"
    rm -rf "$WORK/archive/docs"
    # Without .claude-plugin there is nothing to rewrite; the version check below then reports it.
    if [[ -f "$WORK/archive/.claude-plugin/plugin.json" ]]; then
        sed "s|\./$SKILLS/|./skills/|g" "$WORK/archive/.claude-plugin/plugin.json" > "$WORK/plugin.json"
        cp "$WORK/plugin.json" "$WORK/archive/.claude-plugin/plugin.json"
    fi
fi

# One version for the code, the mirror, the skills and the plugin: every sync checks it.
CODE="$(git show "$SHA:packages/react-native/package.json" | sed -nE 's/^[[:space:]]*"version": "([^"]+)".*/\1/p')"
# Every file bump.py versions must agree, not only the React Native manifest the version is read from.
mkdir "$WORK/full"
git archive "$SHA" -- . ':(exclude)Binaries' | tar -x -C "$WORK/full"
# A commit from before bump.py had --check (2026-12-18) gets only the plugin and skill checks below.
check_all=true
if ! grep -q -- '--check' "$WORK/full/scripts/release/bump.py"; then
    echo "note: bump.py of $BRANCH has no --check; only plugin.json and the skill are compared" >&2
    check_all=false
fi
if [[ -z "$CODE" ]] ||
    { [[ "$check_all" = true ]] && ! python3 -I "$WORK/full/scripts/release/bump.py" --check "$CODE" "$WORK/full"; } ||
    ! grep -q "\"version\": \"$CODE\"" "$WORK/archive/.claude-plugin/plugin.json" ||
    ! grep -qF "This skill describes version $CODE" "$WORK/archive/skills/cylcurlnetworking/SKILL.md"; then
    echo "error: plugin.json or the skill differs from the code version '$CODE' of $BRANCH; nothing pushed" >&2
    exit 1
fi
if [[ -n "$TAG" ]]; then
    # A mirror tag names a release: the same tag must exist here and point at the commit being copied.
    "${GIT[@]}" fetch -q origin --tags
    if [[ "$TAG" != "$CODE" ]] || [[ "$(git rev-parse -q --verify "refs/tags/$TAG^{commit}")" != "$SHA" ]]; then
        echo "error: tag $TAG is not the release of $SHA (code version $CODE); nothing pushed" >&2
        exit 1
    fi
fi

if "${MGIT[@]}" ls-remote --exit-code --heads "$MIRROR_URL" "$DEST" > /dev/null 2>&1; then
    "${MGIT[@]}" clone -q --depth 1 --branch "$DEST" "$MIRROR_URL" "$WORK/mirror"
else
    "${MGIT[@]}" clone -q "$MIRROR_URL" "$WORK/mirror" 2> /dev/null || git -C "$WORK/mirror" init -q
    git -C "$WORK/mirror" checkout -q -B "$DEST"
fi
find "$WORK/mirror" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -R "$WORK/archive/." "$WORK/mirror/"
sed -e "s|@SHA@|$SHA|g" -e "s|@BRANCH@|$BRANCH|g" scripts/spm-mirror-README.md > "$WORK/mirror/README.md"
cd "$WORK/mirror"
git add -A
git remote get-url origin > /dev/null 2>&1 || git remote add origin "$MIRROR_URL"
if git diff --cached --quiet; then
    echo "Mirror branch $DEST is already at $SHA."
else
    git commit -q -m "Sync from ChenYilong/CYLCURLNetworking@$SHA ($BRANCH)"
    "${MGIT[@]}" push -q origin "HEAD:refs/heads/$DEST"
    echo "Mirror branch $DEST is now at $(git rev-parse --short HEAD) (source $SHA)."
fi
if [[ -n "$TAG" ]]; then
    if "${MGIT[@]}" ls-remote --exit-code --tags "$MIRROR_URL" "refs/tags/$TAG" > /dev/null 2>&1; then
        echo "error: the mirror already has tag $TAG; tags are never moved" >&2
        exit 1
    fi
    git tag "$TAG"
    "${MGIT[@]}" push -q origin "refs/tags/$TAG"
    echo "Mirror tag $TAG is at $(git rev-parse --short HEAD)."
fi
