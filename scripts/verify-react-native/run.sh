#!/bin/bash
# Builds the React Native module into a new app and runs it on an iOS simulator against a local TLS server.
# Usage: scripts/verify-react-native/run.sh <booted simulator UDID> [libcurl|cronet]. Needs Node and network access to npm.
# The second argument is the CYLCURLNetworking package trait under test (default libcurl); run both. The app runs the
# Cronet module and then every case of createClient() (App.tsx). The bridge is switched on the way the README of the
# package says: the environment variable CYL_NETWORKING_ENGINES, which this script sets to the trait.
# MODE=reload instead runs the reload check (AppReload.tsx): a Debug build with a Metro server of its own (port METRO_PORT,
# default 18081), since DevSettings.reload() does nothing in a Release build.
# CYL_VERIFY_PORT changes the port of the local server (default 18443). ENGINES=0 leaves it unset, so the cases fail with `unsupported` (only for a look at that failure).
set -euo pipefail
udid=${1:?simulator UDID}
trait=${2:-libcurl}
port=${CYL_VERIFY_PORT:-18443}   # another run on this computer may hold the default
metro=${METRO_PORT:-18081}
mode=${MODE:-cases}
[[ "$mode" == cases || "$mode" == reload ]] || { echo "MODE must be cases or reload"; exit 2; }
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
  export CYL_NETWORKING_ENGINES=$trait
else
  unset CYL_NETWORKING_ENGINES
fi

# The working copy as a Git repository, in place of the package on GitHub.
git -C "$repo" init -q -b master
git -C "$repo" add -A
git -C "$repo" -c user.name=verify -c user.email=verify@localhost commit -q -m verify
manifest="$repo/packages/react-native/ios/Package.swift"
# The working copy in place of the package on GitHub: its URL, and a branch in place of the pinned revision or version.
# So this run never resolves the pin as written: scripts/verify-bridges/pin.sh does that, once per engine.
sed -i '' -e "s|https://github.com/ChenYilong/CYLCURLNetworking.git|file://$repo|g" \
  -e 's|revision: "[0-9a-f]*"|branch: "master"|' -e 's|exact: "[0-9.]*"|branch: "master"|' "$manifest"
grep -q "file://$repo" "$manifest" || { echo "the package URL was not replaced"; exit 1; }

cd "$work"
# No package lifecycle scripts run: nothing here needs them.
npx --yes --ignore-scripts @react-native-community/cli@latest init CylVerify --skip-git-init --skip-install > init.log 2>&1
(cd "$repo/packages/react-native" && npm pack --ignore-scripts --pack-destination "$work") > pack.log 2>&1
cd CylVerify
npm install --ignore-scripts > ../npm.log 2>&1
npm install --ignore-scripts ../cyl-curl-networking-react-native-*.tgz >> ../npm.log 2>&1
source=App.tsx
configuration=Release
if [[ "$mode" == reload ]]; then
  source=AppReload.tsx
  configuration=Debug
fi
sed -e "s|__EXPECTED_ENGINE__|$engine|" -e "s|__SERVER_PORT__|$port|" "$here/$source" > App.tsx
node_modules/.bin/react-native spm add --deintegrate --yes > ../spm.log 2>&1
xcodebuild -project ios/CylVerify.xcodeproj -scheme CylVerify -configuration "$configuration" -destination "id=$udid" \
  -derivedDataPath "$work/dd" build > ../build.log 2>&1

cd "$work"
"$here/../verify-ios/make-cert.sh"
xcrun simctl bootstatus "$udid" -b > /dev/null   # boots the simulator if something shut it down during the build
xcrun simctl keychain "$udid" add-root-cert ca.pem
python3 "$here/../verify-ios/server.py" "$port" leaf.pem leaf.key server.log &
server=$!
trap 'kill $server' EXIT

app=$(find "$work/dd/Build/Products/$configuration-iphonesimulator" -maxdepth 1 -name '*.app' | head -1)
xcrun simctl install "$udid" "$app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
if [[ "$mode" == reload ]]; then
  (cd CylVerify && exec node_modules/.bin/react-native start --port "$metro" --no-interactive) > metro.log 2>&1 &
  metro_pid=$!
  trap 'kill $server $metro_pid' EXIT
  for _ in $(seq 120); do
    [[ $(curl -s "http://localhost:$metro/status") == *running* ]] && break
    sleep 1
  done
  # The Debug app loads its JavaScript from this Metro server, not from the default port.
  xcrun simctl launch "$udid" "$bundle" -RCT_jsLocation "localhost:$metro"
  for _ in $(seq 900); do
    grep -q 'rn-reload-done-' server.log && break
    sleep 1
  done
  xcrun simctl terminate "$udid" "$bundle" || true
  echo "--- server log"
  sort server.log | uniq -c
  echo "work folder: $work"
  # The first load started the slow request, the reload ended it, and the second load passed every case.
  grep -q 'GET /rn-reload-1-reloading' server.log || { echo "the first load did not reach the reload"; exit 1; }
  grep -q 'GET /slow-watch' server.log || { echo "the slow request did not reach the server"; exit 1; }
  ! grep -q 'GET /rn-reload-2-.*-FAIL-' server.log || { echo "a case after the reload failed"; exit 1; }
  grep -q 'GET /rn-reload-done-' server.log || { echo "the second load did not finish"; exit 1; }
  grep -q 'slow-watch-gone' server.log || { echo "the request in flight was not stopped by the reload"; exit 1; }
  echo "React Native reload PASSED ($trait: reload with a request in flight, $(grep -c 'GET /rn-reload-2-.*-PASS-' server.log) cases after it)"
  exit 0
fi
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
