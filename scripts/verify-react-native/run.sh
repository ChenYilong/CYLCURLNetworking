#!/bin/bash
# Builds the React Native module into a new app and runs it on an iOS simulator against a local TLS server.
# Usage: scripts/verify-react-native/run.sh <booted simulator UDID>. Needs Node, CocoaPods and network access to npm.
set -euo pipefail
udid=${1:?simulator UDID}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
repo="$work/CYLCURLNetworking"
rsync -a --exclude '._*' --exclude .git --exclude .build --exclude node_modules "$here/../../" "$repo/"

# The working copy as a Git repository, in place of the package on GitHub.
git -C "$repo" init -q -b master
git -C "$repo" add -A
git -C "$repo" -c user.name=verify -c user.email=verify@localhost commit -q -m verify
sed -i '' "s|https://github.com/ChenYilong/CYLCURLNetworking.git\",\$|file://$repo\",|; s|url: \"https://github.com/ChenYilong/CYLCURLNetworking.git\"|url: \"file://$repo\"|" \
  "$repo/packages/react-native/react-native-cyl-cronet.podspec"

cd "$work"
# No package lifecycle scripts run: nothing here needs them.
npx --yes --ignore-scripts @react-native-community/cli@latest init CylVerify --skip-git-init --install-pods false --skip-install > init.log 2>&1
(cd "$repo/packages/react-native" && npm pack --ignore-scripts --pack-destination "$work") > pack.log 2>&1
cd CylVerify
npm install --ignore-scripts > ../npm.log 2>&1
npm install --ignore-scripts ../react-native-cyl-cronet-*.tgz >> ../npm.log 2>&1
cp "$here/App.tsx" App.tsx
# spm_dependency needs dynamic frameworks.
(cd ios && USE_FRAMEWORKS=dynamic pod install) > ../pod.log 2>&1
# The app target needs the Cronet product too, or the app stops at launch (see add_cronet_to_app.rb).
ruby "$here/add_cronet_to_app.rb" ios/CylVerify.xcodeproj "file://$repo"
xcodebuild -workspace ios/CylVerify.xcworkspace -scheme CylVerify -configuration Release -destination "id=$udid" \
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
