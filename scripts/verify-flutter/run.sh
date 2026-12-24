#!/bin/bash
# Builds the Flutter plugin into a throwaway app and runs it on an iOS simulator against a local TLS server.
# Usage: scripts/verify-flutter/run.sh <booted simulator UDID> [libcurl|cronet]. FLUTTER overrides the flutter command.
# The second argument is the CYLCURLNetworking package trait under test (default libcurl); run both. The test runs the
# Cronet plugin and then every case of CylHttpClient (verify_test.dart). The channel is switched on the way the README
# of the plugin says: the environment variable CYL_NETWORKING_ENGINES, which this script sets to the trait.
# MODE=restart instead runs the hot restart check: restart.sh starts restart_main.dart with `flutter run --machine` (restart.py talks to it), restarts
# the app fully while a request is in flight, and the second start must be able to use new clients.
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
mode=${MODE:-tests}
[[ "$mode" == tests || "$mode" == restart ]] || { echo "MODE must be tests or restart"; exit 2; }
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
if [[ "$mode" == restart ]]; then
  cp "$here/restart_main.dart" app/lib/main.dart
  (cd app && "$here/restart.sh" "$flutter" "$udid" "$work/server.log" "$engine" "$port") > "$work/restart.log" 2>&1 || status=$?
  tail -15 "$work/restart.log"
  sleep 6   # the slow request ends 5 s after it started
  echo "--- server log"
  sort "$work/server.log" | uniq -c
  echo "work folder: $work ($trait trait, expected engine $engine, restart exit $status)"
  grep -q 'GET /slow-watch' "$work/server.log" || { echo "the slow request did not reach the server"; status=1; }
  ! grep -q 'GET /fl-restart-2-.*-FAIL-' "$work/server.log" || { echo "a case after the restart failed"; status=1; }
  # The plugin is not told about a restart, so the old request is expected to finish at the server (its result is dropped).
  grep -E 'slow-watch-(gone|finished)' "$work/server.log" || echo "the old request: neither gone nor finished yet"
  grep -q 'LEAK' "$work/server.log" && { echo "a resolve or connectTo header reached the server"; status=1; }
  [[ "$status" == 0 ]] && echo "Flutter restart check PASSED ($trait, $(grep -c 'GET /fl-restart-2-.*-PASS-' "$work/server.log") cases after the restart)"
  exit $status
fi
# On a very loaded Mac `flutter test` can wait for ever: it finds the Dart VM service of the app in the simulator log, and
# it can start reading that log after the app printed the address. The app then never runs a test, so the server log
# stays at `ready`. Up to 3 attempts, each given 5 minutes to send its first request.
cd app
for attempt in 1 2 3; do
  "$flutter" test integration_test/verify_test.dart -d "$udid" "--dart-define=EXPECTED_ENGINE=$engine" "--dart-define=PORT=$port" > "$work/test.log" 2>&1 &
  test_pid=$!
  for _ in $(seq 60); do
    kill -0 "$test_pid" 2> /dev/null || break
    [[ $(wc -l < "$work/server.log") -gt 1 ]] && break
    sleep 5
  done
  if kill -0 "$test_pid" 2> /dev/null && [[ $(wc -l < "$work/server.log") -le 1 ]]; then
    echo "attempt $attempt: no request in 5 minutes, flutter did not find the app; starting again"
    kill "$test_pid" || true
    xcrun simctl terminate "$udid" com.chenyilong.cylverify || true
    continue
  fi
  wait "$test_pid" || status=$?
  break
done
cd "$work"
[[ $(wc -l < "$work/server.log") -gt 1 ]] || { echo "the app sent no request in 3 attempts"; status=1; }
tail -40 "$work/test.log"
echo "--- server log"
sort "$work/server.log" | uniq -c
echo "work folder: $work ($trait trait, expected engine $engine, flutter exit $status)"
grep -q 'LEAK' "$work/server.log" && { echo "a resolve or connectTo header reached the server"; status=1; }
[[ "$status" == 0 ]] && echo "Flutter verification PASSED ($trait)"
exit $status
