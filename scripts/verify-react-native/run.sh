#!/bin/bash
# Builds the React Native module into a new app and runs it on an iOS simulator against a local TLS server.
# Usage: scripts/verify-react-native/run.sh <booted simulator UDID>. Needs Node and network access to npm.
# ENGINES=1 builds the CylHttpClient bridge too: Package.engines.swift is copied over Package.swift first (compile check; the app only runs the Cronet module).
set -euo pipefail
udid=${1:?simulator UDID}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
repo="$work/CYLCURLNetworking"
rsync -a --exclude '._*' --exclude .git --exclude .build --exclude node_modules "$here/../../" "$repo/"

if [ "${ENGINES:-0}" = 1 ]; then
  cp "$repo/packages/react-native/ios/Package.engines.swift" "$repo/packages/react-native/ios/Package.swift"
fi

# The working copy as a Git repository, in place of the package on GitHub.
git -C "$repo" init -q -b master
git -C "$repo" add -A
git -C "$repo" -c user.name=verify -c user.email=verify@localhost commit -q -m verify
manifest="$repo/packages/react-native/ios/Package.swift"
sed -i '' "s|\.package(url: \"https://github.com/ChenYilong/CYLCURLNetworking.git\", [^)]*)|.package(url: \"file://$repo\", branch: \"master\")|" \
  "$manifest"
grep -q "file://$repo" "$manifest" || { echo "the package URL was not replaced"; exit 1; }

cd "$work"
# No package lifecycle scripts run: nothing here needs them.
npx --yes --ignore-scripts @react-native-community/cli@latest init CylVerify --skip-git-init --skip-install > init.log 2>&1
(cd "$repo/packages/react-native" && npm pack --ignore-scripts --pack-destination "$work") > pack.log 2>&1
cd CylVerify
npm install --ignore-scripts > ../npm.log 2>&1
npm install --ignore-scripts ../cyl-curl-networking-react-native-*.tgz >> ../npm.log 2>&1
cp "$here/App.tsx" App.tsx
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
for _ in $(seq 60); do
  grep -q 'rn-result-' server.log && break
  sleep 1
done
xcrun simctl terminate "$udid" "$bundle" || true
echo "--- server log"
sort server.log | uniq -c
echo "work folder: $work"
grep -q 'rn-result-not_started_200_QToy_Qjow-close' server.log && echo 'React Native verification PASSED'
