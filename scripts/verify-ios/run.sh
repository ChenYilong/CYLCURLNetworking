#!/bin/bash
# Verifies CYLCronet, CYLLocalProxy and the demo app on an iOS simulator against a local TLS server.
# Usage: scripts/verify-ios/run.sh <booted simulator UDID>. Use your own simulator: it gets a test root certificate.
# Env CYL_DEMO_ONLY=1 skips the package tests (only the demo app); CYL_SCREENSHOT_DIR=<folder> keeps the demo's
# screenshot there as ios-CYLCURLNetworkingDemo.png (ci.yml, job ios-screenshots).
set -euo pipefail
udid=${1:?simulator UDID}
here=$(cd "$(dirname "$0")" && pwd)
# First line of every log: what was tested.
if commit=$(git -C "$here" rev-parse HEAD 2>/dev/null) && changes=$(git -C "$here" status --porcelain 2>/dev/null); then
  echo "commit $commit $([[ -z "$changes" ]] && echo "clean tree" || echo "tree not clean")"
else
  echo "commit unknown"
fi
screenshots=
if [[ -n "${CYL_SCREENSHOT_DIR:-}" ]]; then mkdir -p "$CYL_SCREENSHOT_DIR"; screenshots=$(cd "$CYL_SCREENSHOT_DIR" && pwd); fi
work=$(mktemp -d /tmp/cylverify.XXXXXX)
rsync -a --exclude '._*' --exclude .git --exclude .build "$here/../../" "$work/repo/"
mkdir "$work/repo/VerifyTests"
cp "$here/VerifyTests.swift" "$here/VerifySessionTests.swift" "$work/repo/VerifyTests/"
mkdir "$work/repo/VerifyObjC"
cp "$here/VerifyObjCTests.m" "$work/repo/VerifyObjC/"
cat >> "$work/repo/Package.swift" <<'SWIFT'
package.targets.append(.testTarget(name: "CYLVerifyObjCTests", dependencies: ["CYLCronet"], path: "VerifyObjC"))
package.targets.append(.testTarget(name: "CYLVerifyTests", dependencies: ["CYLCURLNetworking", "CYLLocalProxy"], path: "VerifyTests"))
SWIFT

cd "$work"
"$here/make-cert.sh"
xcrun simctl keychain "$udid" add-root-cert ca.pem

python3 "$here/server.py" 18443 leaf.pem leaf.key server.log &
server=$!
python3 -I "$here/httpbin.py" 8080 & # CYLCurlTests' hosts (TestFixtures.swift)
httpbin=$!
cleanup() {
  local rc=$?
  kill $server $httpbin 2>/dev/null
  [[ $rc -ne 0 ]] && tail -n 15 "$work/test.log" 2>/dev/null
  return 0
}
trap cleanup EXIT
sleep 1
kill -0 "$server" 2>/dev/null && kill -0 "$httpbin" 2>/dev/null || { echo "a local server did not start: is port 8080, 8081 or 18443 taken?"; exit 1; }

cd repo
status=0
if [[ -z "${CYL_DEMO_ONLY:-}" ]]; then
xcodebuild test -scheme CYLCURLNetworking-Package -destination "id=$udid" -derivedDataPath "$work/dd" \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 120 -maximum-test-execution-time-allowance 300 > "$work/test.log" 2>&1 || status=$?
# One summary line first (a runner may cut the long log): exit code and test cases, each counted once.
read -r passed skipped failed < <(grep -Eo "Test Case '[^']*' (passed|failed|skipped)" "$work/test.log" | sort -u \
  | awk '{n[$NF]++} END {print n["passed"] + 0, n["skipped"] + 0, n["failed"] + 0}')
echo "run.sh: xcodebuild exit $status; $((passed + skipped + failed)) run, $passed passed, $skipped skipped, $failed failed"
if [[ "$status" -eq 0 ]] && [[ "$passed" -eq 0 ]]; then echo "run.sh: no test case passed"; status=1; fi
grep -E "CYLVERIFY|error:|Test Case .*(passed|failed|skipped)|Executed|TEST (SUCCEEDED|FAILED)" "$work/test.log" || true
fi
# The demo app, pointed at this copy of the package instead of the released one, sends one request with a resolve header.
python3 -I - CYLCURLNetworkingDemo/CYLCURLNetworkingDemo.xcodeproj <<'PY'
import pathlib, re, shutil, sys
project = pathlib.Path(sys.argv[1])
text, count = re.subn(r"isa = XCRemoteSwiftPackageReference;.*?\};\s*\};",
                      "isa = XCLocalSwiftPackageReference; relativePath = ..; };",
                      (project / "project.pbxproj").read_text(), flags=re.S)
assert count == 1, "the demo's remote package reference was not found"
(project / "project.pbxproj").write_text(text)
shutil.rmtree(project / "project.xcworkspace/xcshareddata/swiftpm", ignore_errors=True)
PY
demo=com.chenyilong.CYLCURLNetworkingDemo
xcodebuild -project CYLCURLNetworkingDemo/CYLCURLNetworkingDemo.xcodeproj -scheme CYLCURLNetworkingDemo \
  -destination "id=$udid" -derivedDataPath "$work/demo-dd" build > "$work/demo-build.log" 2>&1 \
  || { grep -E "error:|BUILD FAILED" "$work/demo-build.log"; exit 1; }
xcrun simctl install "$udid" "$work/demo-dd/Build/Products/Debug-iphonesimulator/CYLCURLNetworkingDemo.app"
xcrun simctl launch --console-pty "$udid" "$demo" -url https://nomap.cyl.test:18443/demo \
  -resolve nomap.cyl.test:18443:127.0.0.1 > "$work/demo.out" 2>&1 &
for _ in $(seq 1 30); do grep -q CYLDEMO "$work/demo.out" && break; sleep 1; done
grep CYLDEMO "$work/demo.out" || true
xcrun simctl io "$udid" screenshot "$work/demo.png" > /dev/null 2>&1
if [[ -n "$screenshots" ]]; then cp "$work/demo.png" "$screenshots/ios-CYLCURLNetworkingDemo.png"; fi
xcrun simctl terminate "$udid" "$demo"
grep -q 'CYLDEMO HTTP 200' "$work/demo.out" || { echo "the demo app got no 200"; status=1; }
grep -q 'GET /demo host=nomap.cyl.test:18443' "$work/server.log" || { echo "the demo request never arrived"; status=1; }

echo "--- server log"
sort "$work/server.log" | uniq -c
if [[ -z "${CYL_DEMO_ONLY:-}" ]]; then
grep -q 'sni=wrong.cyl.test' "$work/server.log" || { echo "the certificate name check never reached the server"; status=1; }
grep -q 'host=api.cyl.test:18443 ua=Cronet/154' "$work/server.log" || { echo "no default User-Agent was sent"; status=1; }
fi
if grep -q 'LEAK' "$work/server.log"; then echo "a resolve / connectTo header reached the server"; status=1; fi
echo "work folder: $work (xcodebuild exit $status)"
exit $status
