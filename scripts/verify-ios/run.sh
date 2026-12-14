#!/bin/bash
# Verifies CYLCronet and CYLLocalProxy on an iOS simulator against a local TLS server.
# Usage: scripts/verify-ios/run.sh <booted simulator UDID>. Use your own simulator: it gets a test root certificate.
set -euo pipefail
udid=${1:?simulator UDID}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
rsync -a --exclude '._*' --exclude .git --exclude .build "$here/../../" "$work/repo/"
mkdir "$work/repo/VerifyTests"
cp "$here/VerifyTests.swift" "$work/repo/VerifyTests/"
cat >> "$work/repo/Package.swift" <<'SWIFT'
package.targets.append(.testTarget(name: "CYLVerifyTests", dependencies: ["CYLCronet", "CYLLocalProxy"], path: "VerifyTests"))
SWIFT

cd "$work"
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=CYL verify root" -keyout ca.key -out ca.pem \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj "/CN=api.cyl.test" -keyout leaf.key -out leaf.csr 2>/dev/null
printf 'subjectAltName=DNS:api.cyl.test,DNS:proxy.cyl.test\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > leaf.ext
openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -extfile leaf.ext -out leaf.pem 2>/dev/null
xcrun simctl keychain "$udid" add-root-cert ca.pem

python3 "$here/server.py" 18443 leaf.pem leaf.key server.log &
server=$!
trap 'kill $server' EXIT

cd repo
status=0
xcodebuild test -scheme Cronet-Package -destination "id=$udid" -derivedDataPath "$work/dd" > "$work/test.log" 2>&1 || status=$?
grep -E "CYLVERIFY|error:|Test Case .*(passed|failed)|Executed|TEST (SUCCEEDED|FAILED)" "$work/test.log" || true
echo "--- server log"
sort "$work/server.log" | uniq -c
grep -q 'sni=wrong.cyl.test' "$work/server.log" || { echo "the certificate name check never reached the server"; status=1; }
echo "work folder: $work (xcodebuild exit $status)"
exit $status
