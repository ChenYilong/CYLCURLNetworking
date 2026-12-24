#!/bin/bash
# Builds the Flutter plugin into a throwaway app and runs it on an iOS simulator against a local TLS server.
# Usage: scripts/verify-flutter/run.sh <booted simulator UDID> [libcurl|cronet]. FLUTTER overrides the flutter command.
# The second argument is the CYLCURLNetworking package trait under test (default libcurl); run both. The test runs the
# Cronet plugin and then every case of CylHttpClient (verify_test.dart). The channel is switched on the way the README
# of the plugin says: the environment variable CYL_NETWORKING_ENGINES, which this script sets to the trait.
# CYL_VERIFY_PORT changes the port of the local server (default 18443). ENGINES=0 leaves it unset, so the cases fail with `unsupported` (only for a look at that failure).
set -euo pipefail
udid=${1:?simulator UDID}
trait=${2:-libcurl}
case "$trait" in
  libcurl) engine=libcurl ;;
  cronet) engine=Cronet ;;
  *) echo "trait must be libcurl or cronet"; exit 2 ;;
esac
port=${CYL_VERIFY_PORT:-18443}   # another run on this computer may hold the default
flutter=${FLUTTER:-flutter}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
repo="$work/CYLCURLNetworking"
rsync -a --exclude '._*' --exclude .git --exclude .build --exclude .dart_tool --exclude build "$here/../../" "$repo/"
plugin="$repo/packages/flutter/cyl_cronet"
if [[ "${ENGINES:-1}" == 1 ]]; then
  export CYL_NETWORKING_ENGINES=$trait
else
  unset CYL_NETWORKING_ENGINES
fi
# The working copy instead of the Git branch: a path in place of the pinned revision or version.
# So this run never resolves the pin as written: scripts/verify-bridges/pin.sh does that, once per engine.
manifest="$plugin/ios/cyl_curl_networking/Package.swift"
sed -i '' -e "s|\.package(url: \"https://github.com/ChenYilong/CYLCURLNetworking.git\", revision: \"[0-9a-f]*\",|.package(name: \"CYLCURLNetworking\", path: \"$repo\",|" \
  -e "s|\.package(url: \"https://github.com/ChenYilong/CYLCURLNetworking.git\", exact: \"[0-9.]*\")|.package(name: \"CYLCURLNetworking\", path: \"$repo\")|" "$manifest"
[[ $(grep -c "path: \"$repo\"" "$manifest") == 2 ]] || { echo "the package URL was not replaced"; exit 1; }

cd "$work"
"$flutter" create --platforms ios --org com.chenyilong --project-name cylverify app > create.log
cd app
sed -i '' 's/sdk: \^.*/sdk: ^3.13.0/' pubspec.yaml
sed -i '' "s|^dependencies:|dependencies:\\
  cyl_curl_networking:\\
    path: $plugin|; s|^dev_dependencies:|dev_dependencies:\\
  integration_test:\\
    sdk: flutter|; s|^flutter:|flutter:\\
  config:\\
    enable-swift-package-manager: true|" pubspec.yaml
mkdir integration_test
cp "$here/verify_test.dart" integration_test/

cd "$work"
"$here/../verify-ios/make-cert.sh"
xcrun simctl bootstatus "$udid" -b > /dev/null   # boots the simulator if something shut it down during the build
xcrun simctl keychain "$udid" add-root-cert ca.pem
python3 "$here/../verify-ios/server.py" "$port" leaf.pem leaf.key server.log &
server=$!
trap 'kill $server' EXIT

status=0
(cd app && "$flutter" test integration_test/verify_test.dart -d "$udid" "--dart-define=EXPECTED_ENGINE=$engine" "--dart-define=PORT=$port") > "$work/test.log" 2>&1 || status=$?
tail -40 "$work/test.log"
echo "--- server log"
sort "$work/server.log" | uniq -c
echo "work folder: $work ($trait trait, expected engine $engine, flutter exit $status)"
grep -q 'LEAK' "$work/server.log" && { echo "a resolve or connectTo header reached the server"; status=1; }
[[ "$status" == 0 ]] && echo "Flutter verification PASSED ($trait)"
exit $status
