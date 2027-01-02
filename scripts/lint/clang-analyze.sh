#!/usr/bin/env bash
# The Clang static analyzer, then a compile check with -Wall -Werror, on every tracked Objective-C file outside
# Binaries/. Two passes, because with --analyze clang turns compiler warnings off. The React Native bridge files are
# read with the headers of the react-native package, VerifyObjCTests.m with the CYLCronet module of a simulator build.
# Usage: scripts/lint/clang-analyze.sh   (macOS with Xcode; downloads the pinned react-native package)
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d /tmp/cyllint.XXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$repo"
files=()
git ls-files -z '*.m' '*.mm' ':!Binaries' > "$work/files.z" ||
  { echo "clang-analyze: git ls-files failed" >&2; exit 1; }
while IFS= read -r -d '' file; do files+=("$file"); done < "$work/files.z"
[[ "${#files[@]}" -gt 0 ]] || { echo "clang-analyze: no Objective-C files" >&2; exit 1; }

# The version of packages/react-native/package.json (devDependencies).
rn=0.79.2
grep -qE "\"react-native\": \"${rn//./\\.}\"" packages/react-native/package.json ||
  { echo "clang-analyze: react-native $rn is not the version in packages/react-native/package.json" >&2; exit 1; }
. "$repo/scripts/lint/fetch.sh"
fetch "https://registry.npmjs.org/react-native/-/react-native-$rn.tgz" \
  f85b8aa93bc7655bfc27b0dfe966ac6a4d5796312764df8d686bd214b0301716 "$work/react-native.tgz"
mkdir -p "$work/rn" "$work/include/React" "$work/include/RCTDeprecation"
tar -xzf "$work/react-native.tgz" -C "$work/rn" \
  package/React/Base package/React/Modules package/ReactApple/Libraries/RCTFoundation/RCTDeprecation/Exported
cp "$work"/rn/package/React/Base/*.h "$work"/rn/package/React/Modules/*.h "$work/include/React/"
cp "$work"/rn/package/ReactApple/Libraries/RCTFoundation/RCTDeprecation/Exported/*.h "$work/include/RCTDeprecation/"

# Built from a copy: Xcode writes into the package folder.
arch=$(uname -m)
rsync -a --exclude '._*' --exclude .git --exclude .build "$repo/" "$work/repo/"
(cd "$work/repo" && xcodebuild build -scheme CYLCronet -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$work/dd" ARCHS="$arch" > "$work/build.log" 2>&1) ||
  { grep -E "error:|BUILD FAILED" "$work/build.log" >&2 || tail -n 20 "$work/build.log" >&2; exit 1; }
modules=$work/dd/Build/Intermediates.noindex/GeneratedModuleMaps-iphonesimulator
frameworks=$(xcrun --sdk iphonesimulator --show-sdk-platform-path)/Developer/Library/Frameworks

status=0
for file in "${files[@]}"; do
  echo "analyze $file"
  flags=(-target "$arch-apple-ios15.0-simulator" -fobjc-arc -fmodules -fmodules-cache-path="$work/modules"
    -fmodule-map-file="$modules/CYLCronet.modulemap" -I "$modules" -F "$frameworks" -I "$work/include")
  xcrun --sdk iphonesimulator clang --analyze --analyzer-output text -Xclang -analyzer-werror "${flags[@]}" \
    -o /dev/null "$file" || status=1
  xcrun --sdk iphonesimulator clang -fsyntax-only -Wall -Werror "${flags[@]}" "$file" || status=1
done
[[ "$status" -eq 0 ]] && echo "clang-analyze: ${#files[@]} files, no findings"
exit "$status"
