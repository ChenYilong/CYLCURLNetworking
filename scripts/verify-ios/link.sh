#!/bin/bash
# Builds and links the package's test bundles, without running them, for a generic iOS device (arm64, no signing) and
# for the x86_64 simulator. A static library alone does not show missing symbols; a linked bundle does.
# Usage: scripts/verify-ios/link.sh [<more xcodebuild arguments>], for example -jobs 2
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if commit=$(git -C "$here" rev-parse HEAD 2>/dev/null) && changes=$(git -C "$here" status --porcelain 2>/dev/null); then
  echo "commit $commit $([[ -z "$changes" ]] && echo "clean tree" || echo "tree not clean")"
else
  echo "commit unknown"
fi
work=$(mktemp -d /tmp/cylverify.XXXXXX)
rsync -a --exclude '._*' --exclude .git --exclude .build "$here/../../" "$work/repo/"
extra=("$@")
cd "$work/repo"

build() { # <log name> <xcodebuild arguments>
  local name=$1 status=0
  shift
  xcodebuild build-for-testing -scheme CYLCURLNetworking-Package -derivedDataPath "$work/$name" CODE_SIGNING_ALLOWED=NO "$@" ${extra[@]+"${extra[@]}"} \
    > "$work/$name.log" 2>&1 || status=$?
  grep -E "error:|Undefined symbol|TEST BUILD (SUCCEEDED|FAILED)" "$work/$name.log" || true
  echo "$name: exit $status"
  [[ $status -eq 0 ]]
}

build device -destination 'generic/platform=iOS'
build simulator-x86_64 -destination 'generic/platform=iOS Simulator' ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO
for binary in "$work"/device/Build/Products/*/CYLCurlTests.xctest/CYLCurlTests \
              "$work"/simulator-x86_64/Build/Products/*/CYLCurlTests.xctest/CYLCurlTests; do
  archs=$(lipo -archs "$binary") # fails, and ends the script, when the bundle is missing
  echo "linked $(basename "$(dirname "$(dirname "$binary")")"): $archs"
done
echo "work folder: $work"
