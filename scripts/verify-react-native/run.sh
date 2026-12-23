#!/bin/bash
# Builds the React Native module into a new app and runs it on an iOS simulator against a local TLS server.
# Usage: scripts/verify-react-native/run.sh <booted simulator UDID> [libcurl|cronet]. Needs Node and network access to npm.
# The second argument is the CYLCURLNetworking package trait under test (default libcurl); run both. The app runs the
# Cronet module and then every case of createClient() (App.tsx). ENGINES=0 leaves the CylHttpClient bridge out of the
# build, so the cases fail with `unsupported` (only for a look at that failure); the default copies
# Package.engines.swift over Package.swift in the throwaway copy, as the README of the package says.
set -euo pipefail
udid=${1:?simulator UDID}
trait=${2:-libcurl}
case "$trait" in
  libcurl) engine=libcurl ;;
  cronet) engine=Cronet ;;
  *) echo "trait must be libcurl or cronet"; exit 2 ;;
esac
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
repo="$work/CYLCURLNetworking"
rsync -a --exclude '._*' --exclude .git --exclude .build --exclude node_modules "$here/../../" "$repo/"

if [[ "${ENGINES:-1}" == 1 ]]; then
  cp "$repo/packages/react-native/ios/Package.engines.swift" "$repo/packages/react-native/ios/Package.swift"
fi

# The working copy as a Git repository, in place of the package on GitHub.
git -C "$repo" init -q -b master
git -C "$repo" add -A
git -C "$repo" -c user.name=verify -c user.email=verify@localhost commit -q -m verify
manifest="$repo/packages/react-native/ios/Package.swift"
traits=""
if [[ "$trait" == cronet ]]; then traits=', traits: ["Cronet"]'; fi
sed -i '' "s|\.package(url: \"https://github.com/ChenYilong/CYLCURLNetworking.git\", [^)]*)|.package(url: \"file://$repo\", branch: \"master\"$traits)|" \
  "$manifest"
grep -q "file://$repo" "$manifest" || { echo "the package URL was not replaced"; exit 1; }

cd "$work"
# No package lifecycle scripts run: nothing here needs them.
npx --yes --ignore-scripts @react-native-community/cli@latest init CylVerify --skip-git-init --skip-install > init.log 2>&1
(cd "$repo/packages/react-native" && npm pack --ignore-scripts --pack-destination "$work") > pack.log 2>&1
cd CylVerify
npm install --ignore-scripts > ../npm.log 2>&1
npm install --ignore-scripts ../cyl-curl-networking-react-native-*.tgz >> ../npm.log 2>&1
sed "s|__EXPECTED_ENGINE__|$engine|" "$here/App.tsx" > App.tsx
node_modules/.bin/react-native spm add --deintegrate --yes > ../spm.log 2>&1
xcodebuild -project ios/CylVerify.xcodeproj -scheme CylVerify -configuration Release -destination "id=$udid" \
  -derivedDataPath "$work/dd" build > ../build.log 2>&1

cd "$work"
"$here/../verify-ios/make-cert.sh"
xcrun simctl keychain "$udid" add-root-cert ca.pem
python3 "$here/../verify-ios/server.py" 18443 leaf.pem leaf.key server.log &
server=$!
trap 'kill $server' EXIT

app=$(find "$work/dd/Build/Products/Release-iphonesimulator" -maxdepth 1 -name '*.app' | head -1)
xcrun simctl install "$udid" "$app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
xcrun simctl launch "$udid" "$bundle"
for _ in $(seq 180); do
  grep -q 'rn-done-' server.log && break
  sleep 1
done
xcrun simctl terminate "$udid" "$bundle" || true
echo "--- server log"
sort server.log | uniq -c
echo "--- cases ($trait trait, expected engine $engine)"
grep -o 'rn-case-[^ ]*' server.log | sed 's|-close$||' || true
echo "work folder: $work"
# The Cronet module, then every case: no FAIL, and as many PASS lines as the app says it ran.
total=$(grep -o 'rn-done-[0-9]*' server.log | head -1 | sed 's/rn-done-//')
passed=$(grep -c 'GET /rn-case-.*-PASS-' server.log || true)
failed=$(grep -c 'GET /rn-case-.*-FAIL-' server.log || true)
grep -q 'rn-result-not_started_200_QToy_Qjow-close' server.log || { echo "the Cronet module check did not pass"; exit 1; }
[[ -n "$total" && "$failed" == 0 && "$passed" == "$total" ]] || { echo "cases: ${passed:-0} passed, $failed failed, ${total:-none} expected"; exit 1; }
grep -q 'LEAK' server.log && { echo "a resolve or connectTo header reached the server"; exit 1; }
echo "React Native verification PASSED ($trait: $total cases)"
