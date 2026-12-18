#!/bin/bash
# Unverified: the test part (<hdc target>) was written without DevEco Studio (2026-12-18); the compile part ran on 2026-12-15.
# Compiles and packages the HarmonyOS HARs (cyl_cronet, and cyl_curl when Binaries/harmonyos/libcurl exists) in a throwaway
# DevEco project. With an hdc target, also runs the shared engine tests (RCP, libcurl) on that emulator or device against
# scripts/verify-ios/server.py on port 18443.
# Usage: scripts/verify-harmonyos/run.sh [<hdc target>]   (needs DevEco Studio; DEVECO overrides its Contents folder)
# Env: CYL_HARMONY_SIGNING=<file with one signingConfigs entry named "default"> if the install demands a signature;
#      CYL_SERVER_IP=<LAN IP of this computer> when the device cannot reach 127.0.0.1 through `hdc rport`.
set -euo pipefail
deveco=${DEVECO:-/Applications/DevEco-Studio.app/Contents}
export DEVECO_SDK_HOME="$deveco/sdk" JAVA_HOME="$deveco/jbr/Contents/Home"
export PATH="$deveco/tools/node/bin:$JAVA_HOME/bin:$PATH"
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
target=${1:-}
work=$(mktemp -d /tmp/cylverify.XXXXXX)
project="$work/packages/harmonyos"
mkdir -p "$project/hvigor" "$project/AppScope/resources/base/element" "$project/AppScope/resources/base/media"
rsync -a --exclude '._*' "$repo/packages/harmonyos/cyl_cronet" "$repo/packages/harmonyos/cyl_curl" "$project/"
modules=(cyl_cronet)
if [ -d "$repo/Binaries/harmonyos/libcurl" ]; then
  mkdir -p "$work/Binaries/harmonyos"
  rsync -a --exclude '._*' "$repo/Binaries/harmonyos/libcurl" "$work/Binaries/harmonyos/"
  # The documented way to package a third-party .so; the owner confirms whether the IMPORTED target alone is enough.
  for abi_dir in "$repo"/Binaries/harmonyos/libcurl/*/; do
    abi=$(basename "$abi_dir")
    [ "$abi" = include ] && continue
    mkdir -p "$project/cyl_curl/libs/$abi"
    cp "$abi_dir/libcylcurl.so" "$project/cyl_curl/libs/$abi/"
  done
  modules+=(cyl_curl)
else
  echo "cyl_curl: skipped, no Binaries/harmonyos/libcurl"
fi

signing=""; signing_ref=""
if [ -n "${CYL_HARMONY_SIGNING:-}" ]; then
  signing=$(cat "$CYL_HARMONY_SIGNING"); signing_ref=', "signingConfig": "default"'
fi
module_json=""
for m in "${modules[@]}"; do module_json+="{ \"name\": \"$m\", \"srcPath\": \"./$m\" }, "; done
cat > "$project/build-profile.json5" <<JSON
{ "app": { "signingConfigs": [ $signing ], "products": [ { "name": "default", "compatibleSdkVersion": "5.1.0(18)",
      "targetSdkVersion": "6.0.1(21)", "runtimeOS": "HarmonyOS"$signing_ref } ], "buildModeSet": [ { "name": "debug" } ] },
  "modules": [ ${module_json%, } ] }
JSON
cd "$project"
echo "import { appTasks } from '@ohos/hvigor-ohos-plugin'; export default { system: appTasks, plugins: [] };" > hvigorfile.ts
for m in "${modules[@]}"; do
  echo "import { harTasks } from '@ohos/hvigor-ohos-plugin'; export default { system: harTasks, plugins: [] };" > "$m/hvigorfile.ts"
done
echo '{ "apiType": "stageMode", "buildOption": {}, "targets": [ { "name": "default" } ] }' > cyl_cronet/build-profile.json5  # cyl_curl keeps its committed one
echo '{ "modelVersion": "5.0.0", "dependencies": {} }' > hvigor/hvigor-config.json5
echo '{ "app": { "bundleName": "com.chenyilong.cylverify", "versionCode": 1, "versionName": "1.0.0", "label": "$string:app_name", "icon": "$media:icon" } }' > AppScope/app.json5
echo '{ "string": [ { "name": "app_name", "value": "verify" } ] }' > AppScope/resources/base/element/string.json
printf '\x89PNG\r\n\x1a\n' > AppScope/resources/base/media/icon.png
hvigorw="$deveco/tools/hvigor/bin/hvigorw"
ohpm="$deveco/tools/ohpm/bin/ohpm"

if [ -z "$target" ]; then
  echo '{ "modelVersion": "5.0.0", "dependencies": {} }' > oh-package.json5
  if [ "${#modules[@]}" -gt 1 ]; then "$ohpm" install --all; fi  # cyl_curl has file: dependencies
  for m in "${modules[@]}"; do
    "$hvigorw" --no-daemon --mode module -p "module=$m@default" -p product=default assembleHar
  done
  find . -name '*.har' -path '*/build/*'
  echo "work folder: $project"
  exit 0
fi

# ---- Tests on a device (everything below is unverified) ----
hdc=$(command -v hdc || echo "$deveco/sdk/default/openharmony/toolchains/hdc")
server_ip=${CYL_SERVER_IP:-127.0.0.1}
mkdir -p "$work/certs" && cd "$work/certs"
bash "$repo/scripts/verify-ios/make-cert.sh"
python3 -I "$repo/scripts/verify-ios/server.py" 18443 "$work/certs/leaf.pem" "$work/certs/leaf.key" "$work/server.log" \
  ${CYL_SERVER_IP:+"$CYL_SERVER_IP"} &
server_pid=$!
cleanup() {
  kill "$server_pid" 2>/dev/null || true
  "$hdc" -t "$target" fport rm tcp:18443 tcp:18443 >/dev/null 2>&1 || true
  "$hdc" -t "$target" uninstall com.chenyilong.cylverify >/dev/null 2>&1 || true
}
trap cleanup EXIT
if [ -z "${CYL_SERVER_IP:-}" ]; then "$hdc" -t "$target" rport tcp:18443 tcp:18443; fi
cd "$project"

# The throwaway CA, as a TypeScript string constant for the tests.
ca_pem=$(awk '{ printf "%s\\n", $0 }' "$work/certs/ca.pem")
echo '{ "modelVersion": "5.0.0", "dependencies": {}, "devDependencies": { "@ohos/hypium": "1.0.21" } }' > oh-package.json5

scaffold() { # <module> <suite source>: the hypium entry files of one module's ohosTest
  local m=$1 dir="$project/$1/src/ohosTest"
  mkdir -p "$dir/ets/test" "$dir/ets/testability" "$dir/ets/testrunner"
  cat > "$dir/module.json5" <<JSON
{ "module": { "name": "${m}_test", "type": "feature", "deviceTypes": [ "default", "tablet", "2in1" ],
    "deliveryWithInstall": true, "installationFree": false,
    "abilities": [ { "name": "TestAbility", "srcEntry": "./ets/testability/TestAbility.ets", "exported": true,
      "description": "test", "label": "test", "launchType": "singleton" } ] } }
JSON
  cp "$here/EngineTests.ets" "$dir/ets/test/EngineTests.ets"
  cp "$here/$2" "$dir/ets/test/Suite.ets"
  printf "import suite from './Suite';\nexport default function testsuite(): void {\n  suite();\n}\n" > "$dir/ets/test/List.test.ets"
  printf "export const SERVER_IP: string = '%s';\nexport const CA_PEM: string = '%s';\n" "$server_ip" "$ca_pem" \
    > "$dir/ets/test/VerifyConfig.ets"
  cat > "$dir/ets/testability/TestAbility.ets" <<'ETS'
// Unverified: written without DevEco Studio (2026-12-18).
import { UIAbility, Want, AbilityConstant } from '@kit.AbilityKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { Hypium } from '@ohos/hypium';
import testsuite from '../test/List.test';

export default class TestAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    Hypium.hypiumTest(abilityDelegatorRegistry.getAbilityDelegator(), abilityDelegatorRegistry.getArguments(), testsuite);
  }
}
ETS
  cat > "$dir/ets/testrunner/OpenHarmonyTestRunner.ets" <<'ETS'
// Unverified: written without DevEco Studio (2026-12-18).
import { abilityDelegatorRegistry, TestRunner } from '@kit.TestKit';

export default class OpenHarmonyTestRunner implements TestRunner {
  onPrepare(): void {
  }

  onRun(): void {
    const delegator = abilityDelegatorRegistry.getAbilityDelegator();
    const bundleName = abilityDelegatorRegistry.getArguments().bundleName;
    delegator.executeShellCommand('aa start -d 0 -a TestAbility -b ' + bundleName, () => {
    });
  }
}
ETS
}
for m in "${modules[@]}"; do
  suite=RcpList.test.ets; [ "$m" = cyl_curl ] && suite=CurlList.test.ets
  scaffold "$m" "$suite"
done
"$ohpm" install --all

status=0
for m in "${modules[@]}"; do
  echo "== $m =="
  "$hvigorw" --no-daemon --mode module -p "module=$m@ohosTest" -p product=default assembleHap || { status=1; continue; }
  hap=$(find "$m/build" -name '*.hap' | head -1)
  "$hdc" -t "$target" install -r "$hap" || { status=1; continue; }
  "$hdc" -t "$target" shell aa test -b com.chenyilong.cylverify -m "${m}_test" -s unittest OpenHarmonyTestRunner \
    -s timeout 60000 | tee "$work/$m.test.log" || true
  grep -E '^OHOS_REPORT_(RESULT|CODE)' "$work/$m.test.log" || true
  grep -q 'Failure: 0, Error: 0' "$work/$m.test.log" && grep -q 'OHOS_REPORT_CODE: 0' "$work/$m.test.log" || status=1
done
echo "-- server.log (count of each line) --"
sort "$work/server.log" | uniq -c
if grep -q LEAK "$work/server.log"; then echo "LEAK found in server.log"; status=1; fi
echo "work folder: $project (exit $status)"
exit $status
