#!/bin/bash
# Usage: scripts/ci-publish-screenshots.sh <folder with <platform>-<example>.png files>
#
# Makes the example screenshots visible without downloading artifacts (docs/instructions/ci-cd.md, "Example screenshots"):
# commits them to the `ci-screenshots` branch of ChenYilong/ChenYilong under <project>/<pr-N or branch name>/<platform>/
# (replacing that folder only), then shows them inline in the job summary and in one pull request comment of
# github-actions[bot] that is updated in place and has one section per platform: a run rewrites its own section and keeps
# the other. Every image URL is checked first: one that is malformed, does not load or is not image/png fails the run, and
# its platform's section says so instead of keeping the image of an earlier run. A platform with no image says so in its
# section too. A failed push or image link also fails the run. A refused push fails the run too, unless CYL_NO_SECRETS=true
# (a fork or Dependabot pull request): then it only links the artifacts and posts no comment.
# The images published are copies shrunk like CVCM's scripts/shrink-screenshots.py: at most 603 px wide (no upscaling), aspect
# kept, 256 colours. The folder given as argument keeps its full size. The shrink needs Pillow in the Python named by PYTHON
# (default python3); a failure stops the run before anything is pushed. The example-screenshots job of ci.yml installs it.
# Needs CYL_PUSH_TOKEN (git push only), GH_TOKEN (the comment), GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_SERVER_URL,
# GITHUB_STEP_SUMMARY; PR_NUMBER and HEAD_SHA for pull requests. CYL_PLATFORM is android (default) or ios.
# CYL_DRY_RUN=<file> pushes and comments nothing, loads no URL and writes the comment body to <file>.
# Adapted from scripts/ci-publish-screenshots.sh of ChenYilong/CYLTableViewPlaceHolder.
set -euo pipefail
SOURCE=$(cd "${1:?usage: scripts/ci-publish-screenshots.sh <folder>}" && pwd)
BRANCH=ci-screenshots
# The repository that holds the images. It must be public, or they do not show in the comment.
SHOT_REPO=ChenYilong/ChenYilong
case "${CYL_PLATFORM:-android}" in
  android) PLATFORM=android TITLE=Android ;;
  ios) PLATFORM=ios TITLE=iOS ;;
  *) echo "::error::CYL_PLATFORM must be android or ios, not $CYL_PLATFORM" >&2; exit 1 ;;
esac
MARKER="<!-- cyl-example-screenshots -->"
HEADER="$MARKER"$'\n'"## Example screenshots"
RUN_URL="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
if [[ -n "${PR_NUMBER:-}" ]]; then FOLDER="pr-$PR_NUMBER"; else FOLDER="${GITHUB_REF_NAME:-manual}"; fi
# The pull request's head commit; GITHUB_SHA is the temporary merge commit on pull_request runs.
HEAD=${HEAD_SHA:-${GITHUB_SHA:-unknown}}
FOLDER=${GITHUB_REPOSITORY#*/}/${FOLDER//\//-}/$PLATFORM

# An artifact may keep its PNGs a folder down, so search a few levels.
mapfile -t SHOT_PATHS < <(find "$SOURCE" -maxdepth 3 -name "*.png" -size +0 | sort)
SHOTS=()
for path in "${SHOT_PATHS[@]}"; do SHOTS+=("$(basename "$path")"); done
echo "Found ${#SHOTS[@]} $TITLE screenshot(s): ${SHOTS[*]:-none}"

# Copies of the screenshots, shrunk for the comment. The tokens are removed from Python's environment.
if [[ ${#SHOTS[@]} -gt 0 ]]; then
  SMALL=$(mktemp -d)
  cp "${SHOT_PATHS[@]}" "$SMALL/"
  env -u CYL_PUSH_TOKEN -u GH_TOKEN "${PYTHON:-python3}" -I - "$SMALL" <<'PY'
import sys
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    sys.exit('::error::Pillow is not installed for the Python named by PYTHON (pip install pillow==13.0.0)')

WIDTH = 603  # [EN] CVCM's width: half an iPhone screenshot, so the text stays readable.
COLOURS = 256  # [EN] CVCM's colour count.


def size(path):
    with Image.open(path) as image:
        return image.size


def shrink(path):
    with Image.open(path) as source:
        image = source.convert('RGB')
    if image.width > WIDTH:
        image = image.resize((WIDTH, round(image.height * WIDTH / image.width)), Image.LANCZOS)
    image.quantize(COLOURS, dither=Image.Dither.NONE).save(path, 'PNG', optimize=True)


for path in sorted(Path(sys.argv[1]).glob('*.png')):
    before, bytes_before = size(path), path.stat().st_size
    shrink(path)
    after, bytes_after = size(path), path.stat().st_size
    print(f'{path.name}: {before[0]}x{before[1]} {bytes_before} bytes -> {after[0]}x{after[1]} {bytes_after} bytes')
PY
  mapfile -t SHOT_PATHS < <(find "$SMALL" -maxdepth 1 -name "*.png" -size +0 | sort)
fi

# Prints the pushed commit and nothing else: its output becomes the image URLs.
publish() {
  local work attempt
  work=$(mktemp -d)
  git -C "$work" init -q
  git -C "$work" config user.name "github-actions[bot]"
  git -C "$work" config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  git -C "$work" remote add origin "https://x-access-token:${CYL_PUSH_TOKEN:-}@github.com/$SHOT_REPO.git"
  # A missing or refused token must fail, not ask for a password.
  export GIT_TERMINAL_PROMPT=0
  for attempt in 1 2 3 4; do
    if git -C "$work" fetch -q --depth 1 origin "$BRANCH" 2>/dev/null; then
      git -C "$work" checkout -q -B "$BRANCH" FETCH_HEAD
    else
      git -C "$work" checkout -q --orphan "$BRANCH"
      git -C "$work" rm -rq --cached . >/dev/null 2>&1 || true
      printf '# CI example screenshots\n\nWritten by CI (scripts/ci-publish-screenshots.sh of each project): <project>/<pr-N or branch name>/<platform>/.\n' \
        > "$work/README.md"
    fi
    rm -rf "${work:?}/$FOLDER"
    mkdir -p "$work/$FOLDER"
    cp "${SHOT_PATHS[@]}" "$work/$FOLDER/"
    git -C "$work" add -A
    # Unchanged screenshots make no commit, and git says so on stdout.
    git -C "$work" commit -q -m "Screenshots of $FOLDER from run $GITHUB_RUN_ID of $GITHUB_REPOSITORY" >&2 || true
    if git -C "$work" push -q origin "$BRANCH" 2>/dev/null; then
      git -C "$work" rev-parse HEAD
      return 0
    fi
    echo "Push attempt $attempt was rejected; retrying on the new branch head" >&2
    sleep $((attempt * 2))
  done
  return 1
}

# The section "### <title>" of a comment body: from that heading to the next one.
section_of() { awk -v head="### $1" '{ sub(/\r$/, "") } /^### / { on = ($0 == head) } on' <<< "$2"; }

# Writes the one comment of the pull request with this platform's section replaced and the other one kept. Nothing is
# written without a pull request, nor by a run without secrets that pushed nothing (a fork or Dependabot pull request).
# A comment that cannot be read is left alone: posting anyway would add a second one or drop the other platform's section.
post_comment() {
  local existing old="" BODY name part
  if [[ -z "${PR_NUMBER:-}" || ( -z "$SHA" && "${CYL_NO_SECRETS:-}" == true ) ]]; then return 0; fi
  if ! existing=$(gh api "repos/$GITHUB_REPOSITORY/issues/$PR_NUMBER/comments" --paginate \
      --jq ".[] | select(.user.login == \"github-actions[bot]\" and (.body | startswith(\"$MARKER\"))) | .id"); then
    echo "warning: could not list the comments; nothing posted" >&2
    return 0
  fi
  existing=${existing%%$'\n'*}
  if [[ -n "$existing" ]] && ! old=$(gh api "repos/$GITHUB_REPOSITORY/issues/comments/$existing" --jq .body); then
    echo "warning: could not read the comment; nothing changed" >&2
    return 0
  fi
  BODY=$HEADER
  for name in Android iOS; do
    if [[ "$name" == "$TITLE" ]]; then part=$SECTION; else part=$(section_of "$name" "$old"); fi
    if [[ -n "$part" ]]; then BODY+=$'\n\n'"$part"; fi
  done
  if [[ -n "$existing" ]]; then
    gh api -X PATCH "repos/$GITHUB_REPOSITORY/issues/comments/$existing" -f body="$BODY" >/dev/null || echo "warning: could not update the comment" >&2
  else
    gh api "repos/$GITHUB_REPOSITORY/issues/$PR_NUMBER/comments" -f body="$BODY" >/dev/null || echo "warning: could not comment" >&2
  fi
  return 0
}

# A platform whose image failed: its section says so instead of keeping an earlier image, then the run fails.
fail_notice() {
  SECTION="### $TITLE"$'\n\n'"No $TITLE screenshot for head ${HEAD:0:7} was published: $1 See [run $GITHUB_RUN_ID]($RUN_URL)."
  printf '%s\n\n%s\n' "$HEADER" "$SECTION" >> "$GITHUB_STEP_SUMMARY"
  post_comment
  exit 1
}

SHA=""
if [[ ${#SHOTS[@]} -gt 0 ]]; then
  if [[ -n "${CYL_DRY_RUN:-}" ]]; then
    SHA=0000000000000000000000000000000000000000
  else
    SHA=$(publish) || {
      SHA=""
      if [[ "${CYL_NO_SECRETS:-}" != true ]]; then
        echo "::error::could not push to $BRANCH of $SHOT_REPO: the push token needs Contents write there" >&2
        fail_notice "its push to $SHOT_REPO was refused."
      fi
      echo "warning: could not push to $BRANCH of $SHOT_REPO (no secrets in this run); linking the artifacts only" >&2
    }
  fi
fi

# The URL of a screenshot, pinned to the commit of the ci-screenshots branch.
url() { echo "https://raw.githubusercontent.com/$SHOT_REPO/$SHA/$FOLDER/$1"; }

# The image loads (HTTP success, with retries) and its content type is image/png.
check_image() {
  local type
  type=$(curl -fsSIL --retry 4 --retry-delay 3 --retry-all-errors --max-time 20 -o /dev/null -w '%{content_type}' "$1") || return 1
  [[ "$type" == image/png* ]]
}

# A broken URL must not reach the comment: check the form of each one, then that it loads (skipped on a dry run).
if [[ -n "$SHA" ]]; then
  valid="^https://raw\.githubusercontent\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+/[0-9a-f]{40}/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+/(android|ios)/[A-Za-z0-9._-]+\.png$"
  bad=0
  for shot in "${SHOTS[@]}"; do
    link=$(url "$shot")
    if [[ ! "$link" =~ $valid ]]; then
      echo "::error::malformed image URL: $link" >&2
      bad=1
    elif [[ -z "${CYL_DRY_RUN:-}" ]] && ! check_image "$link"; then
      echo "::error::image URL does not load as image/png: $link" >&2
      bad=1
    fi
  done
  if [[ "$bad" != 0 ]]; then
    echo "::error::an image URL failed the check" >&2
    fail_notice "an image link did not load, so no image is shown."
  fi
fi

SECTION="### $TITLE"$'\n\n'
if [[ ${#SHOTS[@]} -eq 0 ]]; then
  SECTION+="No $TITLE screenshot was produced for head ${HEAD:0:7}; see the screenshot jobs of [this run]($RUN_URL)."
elif [[ -z "$SHA" ]]; then
  SECTION+="Screenshots: ${SHOTS[*]}. Download the \`example-screenshot-$PLATFORM-*\` artifacts from [this run]($RUN_URL)."
else
  SECTION+="| $(printf '%s | ' "${SHOTS[@]%.png}")"$'\n'"|$(printf ':---:|%.0s' "${SHOTS[@]}")"$'\n'"| "
  for shot in "${SHOTS[@]}"; do
    SECTION+="<img src=\"$(url "$shot")\" width=\"180\" alt=\"${shot%.png}\"> | "
  done
  SECTION+=$'\n\n'"Run [$GITHUB_RUN_ID]($RUN_URL) built pull request head \`${HEAD:0:7}\`. The images are pinned to commit \`${SHA:0:7}\` of \`$SHOT_REPO\`, the image repository, not to the pull request head. Full size: the \`example-screenshot-$PLATFORM-*\` artifacts."
fi
printf '%s\n\n%s\n' "$HEADER" "$SECTION" >> "$GITHUB_STEP_SUMMARY"
if [[ -n "${CYL_DRY_RUN:-}" ]]; then
  printf '%s\n\n%s\n' "$HEADER" "$SECTION" > "$CYL_DRY_RUN"
  echo "Dry run: nothing pushed or commented; comment body in $CYL_DRY_RUN"
  exit 0
fi

post_comment
