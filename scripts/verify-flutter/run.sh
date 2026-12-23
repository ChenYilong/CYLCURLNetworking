#!/bin/bash
# Builds the Flutter plugin into a throwaway app and runs it on an iOS simulator against a local TLS server.
# Usage: scripts/verify-flutter/run.sh <booted simulator UDID>. FLUTTER overrides the flutter command.
# ENGINES=1 builds the cyl_http_client channel too: Package.engines.swift is copied over Package.swift first.
set -euo pipefail
udid=${1:?simulator UDID}
flutter=${FLUTTER:-flutter}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
repo="$work/CYLCURLNetworking"
rsync -a --exclude '._*' --exclude .git --exclude .build --exclude .dart_tool --exclude build "$here/../../" "$repo/"
plugin="$repo/packages/flutter/cyl_cronet"
if [ "${ENGINES:-0}" = 1 ]; then
  cp "$plugin/ios/cyl_curl_networking/Package.engines.swift" "$plugin/ios/cyl_curl_networking/Package.swift"
fi
# The working copy instead of the Git branch.
sed -i '' "s|\.package(url: \"https://github.com/ChenYilong/CYLCURLNetworking.git\", [^)]*)|.package(name: \"CYLCURLNetworking\", path: \"$repo\")|" "$plugin/ios/cyl_curl_networking/Package.swift"
grep -q "path: \"$repo\"" "$plugin/ios/cyl_curl_networking/Package.swift" || { echo "the package URL was not replaced"; exit 1; }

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
xcrun simctl keychain "$udid" add-root-cert ca.pem
python3 "$here/../verify-ios/server.py" 18443 leaf.pem leaf.key server.log &
server=$!
trap 'kill $server' EXIT

status=0
(cd app && "$flutter" test integration_test/verify_test.dart -d "$udid") > "$work/test.log" 2>&1 || status=$?
tail -25 "$work/test.log"
echo "--- server log"
sort "$work/server.log" | uniq -c
echo "work folder: $work (flutter exit $status)"
exit $status
