#!/bin/bash
# Usage: scripts/ci-publish-screenshots.sh <folder with <example>.png files>
# Commits the screenshots to the `ci-screenshots` branch as <head sha>/pr-<n>/<name>.png and creates or updates the one
# pull request comment marked <!-- cyl-ci-screenshots -->. Never pushes to another branch.
# Env: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_SERVER_URL, PR_NUMBER, HEAD_SHA; CYL_SCREENSHOT_REMOTE
# replaces the GitHub remote (a local bare repository, for a dry run). Written for bash 3.2.
# Git output goes to stderr and no value of a URL is captured from a command that can print anything else.
set -euo pipefail
source_dir=$(cd "${1:?usage: scripts/ci-publish-screenshots.sh <folder>}" && pwd)
: "${GH_TOKEN:?}" "${GITHUB_REPOSITORY:?}" "${GITHUB_RUN_ID:?}" "${GITHUB_SERVER_URL:?}" "${PR_NUMBER:?}" "${HEAD_SHA:?}"
branch=ci-screenshots
marker='<!-- cyl-ci-screenshots -->'
die() { echo "ci-publish-screenshots.sh: $*" >&2; exit 1; }
[[ $PR_NUMBER =~ ^[0-9]+$ ]] || die "not a pull request number: $PR_NUMBER"
[[ $HEAD_SHA =~ ^[0-9a-f]{40}$ ]] || die "not a commit: $HEAD_SHA"
folder=$HEAD_SHA/pr-$PR_NUMBER

names=()
for path in "$source_dir"/*.png; do
  [[ -s $path ]] || die "no screenshot (or an empty one) in $source_dir"
  name=${path##*/}
  [[ $name =~ ^[A-Za-z0-9_.-]+\.png$ ]] || die "a file name that cannot go into a URL: $name"
  names+=("$name")
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git -C "$work" init -q
git -C "$work" config user.name 'github-actions[bot]'
git -C "$work" config user.email '41898282+github-actions[bot]@users.noreply.github.com'
if [[ -n ${CYL_SCREENSHOT_REMOTE:-} ]]; then
  git -C "$work" remote add origin "$CYL_SCREENSHOT_REMOTE"
else
  git -C "$work" remote add origin "https://x-access-token:$GH_TOKEN@github.com/$GITHUB_REPOSITORY.git"
fi

commit=''
for attempt in 1 2 3 4; do
  found=0
  git -C "$work" ls-remote --exit-code --heads origin "$branch" >/dev/null || found=$?
  if [[ $found -eq 0 ]]; then
    git -C "$work" fetch -q --depth 1 origin "$branch" >&2
    git -C "$work" checkout -q -f -B "$branch" FETCH_HEAD >&2
  elif [[ $found -eq 2 ]]; then # the branch does not exist yet
    git -C "$work" checkout -q --orphan "$branch" >&2
    printf '# CI screenshots\n\nWritten by scripts/ci-publish-screenshots.sh: <head sha>/pr-<n>/<name>.png.\n' > "$work/README.md"
  else
    die "could not read the remote"
  fi
  mkdir -p "$work/$folder"
  cp "$source_dir"/*.png "$work/$folder/"
  git -C "$work" add -A >&2
  # A re-run with the same pixels has nothing to commit: the branch head already holds the files.
  git -C "$work" diff --cached --quiet || git -C "$work" commit -q -m "Screenshots of pull request $PR_NUMBER from run $GITHUB_RUN_ID" >&2
  if git -C "$work" push -q origin "$branch" >&2; then
    commit=$(git -C "$work" rev-parse HEAD)
    break
  fi
  echo "push attempt $attempt was rejected; retrying on the new branch head" >&2
  sleep $((attempt * 2))
done
[[ $commit =~ ^[0-9a-f]{40}$ ]] || die "could not push to $branch"

header='|' rule='|' row='|'
url_pattern='^https://raw\.githubusercontent\.com/[A-Za-z0-9_./-]+\.png$'
for name in "${names[@]}"; do
  url=https://raw.githubusercontent.com/$GITHUB_REPOSITORY/$commit/$folder/$name
  [[ $url =~ $url_pattern ]] || die "not a valid image URL: $url"
  header+=" ${name%.png} |"
  rule+=' :---: |'
  row+=" <img src=\"$url\" width=\"240\" alt=\"${name%.png}\"> |"
done
run_url=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID
body="$marker
### Example screenshots

$header
$rule
$row

Commit ${HEAD_SHA:0:7}, [run $GITHUB_RUN_ID]($run_url)."
if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then printf '%s\n' "$body" >> "$GITHUB_STEP_SUMMARY"; fi

# Only the bot's own comment is updated. A failed listing stops the script, so no second comment is posted.
ids=$(gh api "repos/$GITHUB_REPOSITORY/issues/$PR_NUMBER/comments" --paginate \
  --jq ".[] | select(.user.login == \"github-actions[bot]\" and (.body | startswith(\"$marker\"))) | .id")
id=${ids%%$'\n'*}
if [[ -n $id ]]; then
  gh api -X PATCH "repos/$GITHUB_REPOSITORY/issues/comments/$id" -f body="$body" >/dev/null
else
  gh api "repos/$GITHUB_REPOSITORY/issues/$PR_NUMBER/comments" -f body="$body" >/dev/null
fi
