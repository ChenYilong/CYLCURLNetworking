#!/bin/bash
# Runs the libcurl engine tests (CYLCurlTests) on an iOS simulator against the local server, not the internet.
# Usage: scripts/verify-ios/unit.sh <booted simulator UDID> [<more xcodebuild arguments>]. Env CYL_TEST_PORT (8080).
# Needs node (HTTP/2 server). Use your own simulator: it gets a test root certificate, for the https:// proxy tests.
# Env CYL_TRAITS=Cronet builds the tests with the Cronet trait only (the package default is libcurl): the work copy gets
# `.default(enabledTraits: ["Cronet"])`; the tests that need libcurl skip themselves. Env CYL_TEST_SLOW=1 also runs the
# tests that wait more than a minute, and CYL_TEST_KNOWN_DEFECTS=1 the ones that fail today (the tests name them). It takes the ports 8080, 8081, 18443, 18447-18453 and
# 19443-19449 on this computer, so only one run at a time can use them. Env CYL_ONLY_TESTING=CYLCurlTests/CYLCurlRetryTests
# (a target, class or test) runs just that instead of both test targets.
# Thread Sanitizer: Xcode sets halt_on_error=1, so one report ends the test process. A report about `followedHop` of
# CYLCurlProtocol against its deallocation is a false positive (a small correct program of that shape gives it too).
# A `thread leak` of a thread created by Curl_thread_create is curl's resolver pool, not yet joined. It is an accepted
# exception to TODO-37 until curl is patched and libcurl rebuilt (owner decision, docs/instructions/ci-cd.md).
# TEST_RUNNER_TSAN_OPTIONS=halt_on_error=0 in front of this script keeps the process running and lists every report.
set -euo pipefail
udid=${1:?simulator UDID}
shift
port=${CYL_TEST_PORT:-8080}
here=$(cd "$(dirname "$0")" && pwd)
# First line of every log: what was tested.
if commit=$(git -C "$here" rev-parse HEAD 2>/dev/null) && changes=$(git -C "$here" status --porcelain 2>/dev/null); then
  echo "commit $commit $([[ -z "$changes" ]] && echo "clean tree" || echo "tree not clean")"
else
  echo "commit unknown"
fi
command -v node >/dev/null || { echo "node is not installed: the HTTP/2 tests need it (scripts/verify-ios/h2_server.js)"; exit 1; }
for taken in $(seq 18443 18453) 19443 19444 19445 19446 19447 19448 19449 "$port" "$((port + 1))"; do
  if lsof -nP -iTCP:"$taken" -sTCP:LISTEN > /dev/null 2>&1; then echo "port $taken is taken by another process: wait for it or ask its owner"; exit 1; fi
done
work=$(mktemp -d /tmp/cylverify.XXXXXX)
rsync -a --exclude '._*' --exclude .git --exclude .build "$here/../../" "$work/repo/"

if [[ "${CYL_TRAITS:-}" == Cronet ]]; then
  sed -i '' 's|\.default(enabledTraits: \["libcurl"\])|.default(enabledTraits: ["Cronet"])|' "$work/repo/Package.swift"
  grep -q 'enabledTraits: \["Cronet"\]' "$work/repo/Package.swift" || { echo "the default trait was not replaced"; exit 1; }
  echo "traits: Cronet only"
fi

# TLS server for the custom CA and pinning tests: a throwaway root, read by the tests from the work folder.
(cd "$work" && "$here/make-cert.sh" && openssl x509 -in leaf.pem -pubkey -noout > leaf.pub \
  && openssl x509 -in ca.pem -pubkey -noout > wrong.pub)  # the key of another certificate: a pin that must be refused
# A second server key under the same root, for the redirect pin tests.
mkdir "$work/b"
(cd "$work/b" && openssl req -newkey rsa:2048 -nodes -subj "/CN=localhost" -keyout leaf.key -out leaf.csr 2>/dev/null &&
  openssl x509 -req -in leaf.csr -CA ../ca.pem -CAkey ../ca.key -CAcreateserial -days 30 -extfile ../leaf.ext -out leaf.pem 2>/dev/null)
# The https:// proxy has its own root, trusted by the simulator: CYLCurl has no proxy CA setting. The servers' root
# stays untrusted, so the tests of a custom CA still mean something.
mkdir "$work/proxy"
(cd "$work/proxy" && CYL_ROOT_CN="CYL verify proxy root" "$here/make-cert.sh")
mkdir "$work/expired"
cp "$work/expired.pem" "$work/expired/leaf.pem"
cp "$work/leaf.key" "$work/expired/leaf.key"
xcrun simctl keychain "$udid" add-root-cert "$work/proxy/ca.pem"

python3 -I "$here/httpbin.py" "$port" &
server=$!
python3 -I "$here/server.py" 18443 "$work/leaf.pem" "$work/leaf.key" "$work/server.log" &
tls=$!
python3 -I "$here/pin_servers.py" "$work" "$work/b" "$work/proxy" "$work/expired" > "$work/pin-server.log" &
pins=$!
node "$here/h2_server.js" < <(cat "$work/leaf.pem" "$work/leaf.key") > "$work/h2-server.log" &
h2=$!
python3 -I "$here/../verify-harmonyos/stall.py" 18447 "$work/leaf.pem" "$work/leaf.key" &
stalls=$!
cleanup() {
  local rc=$?
  kill $server $tls $pins $h2 $stalls 2>/dev/null
  [[ $rc -ne 0 ]] && tail -n 15 "$work/test.log" 2>/dev/null
  return 0
}
trap cleanup EXIT
sleep 1
kill -0 "$server" 2>/dev/null && kill -0 "$tls" 2>/dev/null && kill -0 "$pins" 2>/dev/null && kill -0 "$h2" 2>/dev/null && kill -0 "$stalls" 2>/dev/null || { echo "a local server did not start: is port $port, $((port + 1)), 18443, 18447-18453 or 19443-19449 taken?"; exit 1; }

cd "$work/repo"
only=(-only-testing:CYLCurlTests -only-testing:CYLSessionEngineTests)
[[ -z "${CYL_ONLY_TESTING:-}" ]] || only=("-only-testing:$CYL_ONLY_TESTING")
status=0
TEST_RUNNER_CYL_TEST_SLOW="${CYL_TEST_SLOW:-}" TEST_RUNNER_CYL_TEST_KNOWN_DEFECTS="${CYL_TEST_KNOWN_DEFECTS:-}" TEST_RUNNER_CYL_TEST_EXAMPLE="http://localhost:$port/" TEST_RUNNER_CYL_TEST_HTTPBIN="http://localhost:$port/" TEST_RUNNER_CYL_TEST_TLS_DIR="$work" \
  xcodebuild test -scheme CYLCURLNetworking-Package -destination "id=$udid" -derivedDataPath "$work/dd" \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 120 -maximum-test-execution-time-allowance 300 \
  "${only[@]}" "$@" > "$work/test.log" 2>&1 || status=$?
# One summary line first (a runner may cut the long log): exit code and test cases, each counted once.
read -r passed skipped failed < <(grep -Eo "Test Case '[^']*' (passed|failed|skipped)" "$work/test.log" | sort -u \
  | awk '{n[$NF]++} END {print n["passed"] + 0, n["skipped"] + 0, n["failed"] + 0}')
echo "unit.sh: xcodebuild exit $status; $((passed + skipped + failed)) run, $passed passed, $skipped skipped, $failed failed"
if [[ "$status" -eq 0 ]] && [[ "$passed" -eq 0 ]]; then echo "unit.sh: no test case passed"; status=1; fi
# Every test server runs here: a test skipped for a missing one means a server or its folder was not found. Other skips
# are on purpose (CYL_TEST_SLOW, CYL_TRAITS=Cronet, a machine that cannot show the case).
missing=$(grep -cE 'Test skipped - needs (unit\.sh|the local server|the HTTP/2 server|the second port|the TLS server)' "$work/test.log" || true)
if [[ "$status" -eq 0 ]] && [[ "$missing" -gt 0 ]]; then echo "unit.sh: $missing test cases were skipped for a missing server"; status=1; fi
grep -E "RESULT|WARNING: ThreadSanitizer|error:|Test Case .*(passed|failed|skipped)|Executed|TEST (SUCCEEDED|FAILED)" "$work/test.log" || true
echo "work folder: $work (xcodebuild exit $status)"
exit $status
