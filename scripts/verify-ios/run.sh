#!/bin/bash
# Verifies CYLCronet and CYLLocalProxy on an iOS simulator against a local TLS server.
# Usage: scripts/verify-ios/run.sh <booted simulator UDID>. Use your own simulator: it gets a test root certificate.
set -euo pipefail
udid=${1:?simulator UDID}
here=$(cd "$(dirname "$0")" && pwd)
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
trap 'kill $server' EXIT

cd repo
status=0
xcodebuild test -scheme CYLCURLNetworking-Package -destination "id=$udid" -derivedDataPath "$work/dd" > "$work/test.log" 2>&1 || status=$?
grep -E "CYLVERIFY|error:|Test Case .*(passed|failed)|Executed|TEST (SUCCEEDED|FAILED)" "$work/test.log" || true
echo "--- server log"
sort "$work/server.log" | uniq -c
grep -q 'sni=wrong.cyl.test' "$work/server.log" || { echo "the certificate name check never reached the server"; status=1; }
grep -q 'host=api.cyl.test:18443 ua=Cronet/154' "$work/server.log" || { echo "no default User-Agent was sent"; status=1; }
if grep -q 'LEAK' "$work/server.log"; then echo "a resolve / connectTo header reached the server"; status=1; fi
echo "work folder: $work (xcodebuild exit $status)"
exit $status
