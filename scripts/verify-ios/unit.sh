#!/bin/bash
# Runs the libcurl engine tests (CYLCurlTests) on an iOS simulator against the local server, not the internet.
# Usage: scripts/verify-ios/unit.sh <booted simulator UDID>. Env CYL_TEST_PORT (default 8080).
set -euo pipefail
udid=${1:?simulator UDID}
port=${CYL_TEST_PORT:-8080}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
rsync -a --exclude '._*' --exclude .git --exclude .build "$here/../../" "$work/repo/"

python3 -I "$here/httpbin.py" "$port" &
server=$!
trap 'kill $server' EXIT
sleep 1
kill -0 "$server" || { echo "the local server did not start: is port $port taken?"; exit 1; }

cd "$work/repo"
status=0
TEST_RUNNER_CYL_TEST_EXAMPLE="http://localhost:$port/" TEST_RUNNER_CYL_TEST_HTTPBIN="http://localhost:$port/" \
  xcodebuild test -scheme CYLCURLNetworking-Package -destination "id=$udid" -derivedDataPath "$work/dd" \
  -only-testing:CYLCurlTests > "$work/test.log" 2>&1 || status=$?
grep -E "RESULT|error:|Test Case .*(passed|failed|skipped)|Executed|TEST (SUCCEEDED|FAILED)" "$work/test.log" || true
echo "work folder: $work (xcodebuild exit $status)"
exit $status
