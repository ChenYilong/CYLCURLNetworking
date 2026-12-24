#!/bin/bash
# Runs the libcurl engine tests (CYLCurlTests) on an iOS simulator against the local server, not the internet.
# Usage: scripts/verify-ios/unit.sh <booted simulator UDID> [<more xcodebuild arguments>]. Env CYL_TEST_PORT (8080).
set -euo pipefail
udid=${1:?simulator UDID}
shift
port=${CYL_TEST_PORT:-8080}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
rsync -a --exclude '._*' --exclude .git --exclude .build "$here/../../" "$work/repo/"

# TLS server for the custom CA and pinning tests: a throwaway root, read by the tests from the work folder.
(cd "$work" && "$here/make-cert.sh" && openssl x509 -in leaf.pem -pubkey -noout > leaf.pub \
  && openssl x509 -in ca.pem -pubkey -noout > wrong.pub)  # the key of another certificate: a pin that must be refused

python3 -I "$here/httpbin.py" "$port" &
server=$!
python3 -I "$here/server.py" 18443 "$work/leaf.pem" "$work/leaf.key" "$work/server.log" &
tls=$!
cleanup() {
  local rc=$?
  kill $server $tls 2>/dev/null
  [ $rc -ne 0 ] && tail -n 15 "$work/test.log" 2>/dev/null
  return 0
}
trap cleanup EXIT
sleep 1
kill -0 "$server" 2>/dev/null && kill -0 "$tls" 2>/dev/null || { echo "a local server did not start: is port $port or 18443 taken?"; exit 1; }

cd "$work/repo"
status=0
TEST_RUNNER_CYL_TEST_EXAMPLE="http://localhost:$port/" TEST_RUNNER_CYL_TEST_HTTPBIN="http://localhost:$port/" TEST_RUNNER_CYL_TEST_TLS_DIR="$work" \
  xcodebuild test -scheme CYLCURLNetworking-Package -destination "id=$udid" -derivedDataPath "$work/dd" \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 120 -maximum-test-execution-time-allowance 300 \
  -only-testing:CYLCurlTests -only-testing:CYLSessionEngineTests "$@" > "$work/test.log" 2>&1 || status=$?
# One summary line first (a runner may cut the long log): exit code and test cases, each counted once.
read -r passed skipped failed < <(grep -Eo "Test Case '[^']*' (passed|failed|skipped)" "$work/test.log" | sort -u \
  | awk '{n[$NF]++} END {print n["passed"] + 0, n["skipped"] + 0, n["failed"] + 0}')
echo "unit.sh: xcodebuild exit $status; $((passed + skipped + failed)) run, $passed passed, $skipped skipped, $failed failed"
if [ "$status" -eq 0 ] && [ "$passed" -eq 0 ]; then echo "unit.sh: no test case passed"; status=1; fi
grep -E "RESULT|WARNING: ThreadSanitizer|error:|Test Case .*(passed|failed|skipped)|Executed|TEST (SUCCEEDED|FAILED)" "$work/test.log" || true
echo "work folder: $work (xcodebuild exit $status)"
exit $status
