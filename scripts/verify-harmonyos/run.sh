#!/bin/bash
# Passed on an x86_64 emulator on 2026-12-24 (DevEco on Windows) and on an arm64-v8a emulator on 2026-12-28 (DevEco on
# macOS); real devices never ran.
# Compiles and packages the HarmonyOS HARs (cyl_cronet, and cyl_curl when Binaries/harmonyos/libcurl exists) in a throwaway
# DevEco project. With an hdc target, also runs the shared engine tests (RCP, libcurl) on that emulator or device against
# scripts/verify-ios/server.py on ports 18443 and 18444, httpbin.py (plain HTTP, the 303 case) on 18445 and stall.py (servers that
# stall) on 18447 to 18453 (httpbin.py also takes 18446).
# Usage: scripts/verify-harmonyos/run.sh [<hdc target>]   (needs DevEco Studio; DEVECO overrides its Contents folder)
# Windows (Git Bash): the same file; DEVECO is the DevEco Studio folder (C:/Program Files/Huawei/DevEco Studio), python3 must be
# a real Python (or PYTHON names one), and MSYS2_ARG_CONV_EXCL=/CN= keeps make-cert.sh's openssl subject. Needs an LF checkout.
# Env: PYTHON (python3), TMPDIR (/tmp; keep it short on Windows).
# Env: CYL_HARMONY_SIGNING=<file with one signingConfigs entry named "default"> if the install demands a signature;
#      CYL_SERVER_IP=<LAN IP of this computer> when the device cannot reach 127.0.0.1 through `hdc rport`;
#      CYL_TEST_LIVE=1 also runs the libcurl case that asks a public HTTPS host with the system CA file.
#      CYL_TEST_SLOW=1 also runs the case of the pool's idle limit, which takes two minutes.
set -euo pipefail
deveco=${DEVECO:-/Applications/DevEco-Studio.app/Contents}
# macOS keeps Java in jbr/Contents/Home and Node in tools/node/bin; Windows has jbr and tools/node.
java_home="$deveco/jbr/Contents/Home"; [[ -d "$java_home" ]] || java_home="$deveco/jbr"
node_bin="$deveco/tools/node/bin"; [[ -d "$node_bin" ]] || node_bin="$deveco/tools/node"
export DEVECO_SDK_HOME="$deveco/sdk" JAVA_HOME="$java_home"
java_bin="$java_home/bin"
if command -v cygpath > /dev/null; then node_bin=$(cygpath -u "$node_bin"); java_bin=$(cygpath -u "$java_bin"); fi
export PATH="$node_bin:$java_bin:$PATH"
python=${PYTHON:-python3}
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
target=${1:-}
work=$(mktemp -d "${TMPDIR:-/tmp}/cylverify.XXXXXX")
# cp and find, not rsync, which Git Bash lacks; ._* are macOS metadata files.
copy() { cp -R "$@"; find "${@: -1}" -name '._*' -delete; }
project="$work/packages/harmonyos"
mkdir -p "$project/hvigor" "$project/AppScope/resources/base/element" "$project/AppScope/resources/base/media"
copy "$repo/packages/harmonyos/cyl_cronet" "$repo/packages/harmonyos/cyl_curl" "$project/"
modules=(cyl_cronet)
if [[ -d "$repo/Binaries/harmonyos/libcurl" ]]; then
  mkdir -p "$work/Binaries/harmonyos"
  copy "$repo/Binaries/harmonyos/libcurl" "$work/Binaries/harmonyos/"
  # The documented way to package a third-party .so; the owner confirms whether the IMPORTED target alone is enough.
  for abi_dir in "$repo"/Binaries/harmonyos/libcurl/*/; do
    abi=$(basename "$abi_dir")
    [[ -f "$abi_dir/libcylcurl.so" ]] || continue # include/ and licenses/ sit next to the ABI folders
    mkdir -p "$project/cyl_curl/libs/$abi"
    cp "$abi_dir/libcylcurl.so" "$project/cyl_curl/libs/$abi/"
  done
  modules+=(cyl_curl)
else
  echo "cyl_curl: skipped, no Binaries/harmonyos/libcurl"
fi

signing=""; signing_ref=""
if [[ -n "${CYL_HARMONY_SIGNING:-}" ]]; then
  signing=$(cat "$CYL_HARMONY_SIGNING"); signing_ref=', "signingConfig": "default"'
fi
# Without a device the HARs are for a release: built in release mode, so their oh-package.json5 does not say "debug": true.
# With a device the tests install debug HAPs, so only the debug mode exists.
release_mode=""; [[ -n "$target" ]] || release_mode=', { "name": "release" }'
module_json=""
for m in "${modules[@]}"; do module_json+="{ \"name\": \"$m\", \"srcPath\": \"./$m\" }, "; done
cat > "$project/build-profile.json5" <<JSON
{ "app": { "signingConfigs": [ $signing ], "products": [ { "name": "default", "compatibleSdkVersion": "5.1.0(18)",
      "targetSdkVersion": "6.0.1(21)", "runtimeOS": "HarmonyOS"$signing_ref } ], "buildModeSet": [ { "name": "debug" }$release_mode ] },
  "modules": [ ${module_json%, } ] }
JSON
cd "$project"
echo "import { appTasks } from '@ohos/hvigor-ohos-plugin'; export default { system: appTasks, plugins: [] };" > hvigorfile.ts
for m in "${modules[@]}"; do
  echo "import { harTasks } from '@ohos/hvigor-ohos-plugin'; export default { system: harTasks, plugins: [] };" > "$m/hvigorfile.ts"
done
echo '{ "apiType": "stageMode", "buildOption": {}, "targets": [ { "name": "default" }, { "name": "ohosTest" } ] }' > cyl_cronet/build-profile.json5  # cyl_curl keeps its committed one
echo '{ "modelVersion": "5.0.0", "dependencies": {} }' > hvigor/hvigor-config.json5
# shellcheck disable=SC2016  # $string:… and $media:… are DevEco resource references, not shell
echo '{ "app": { "bundleName": "com.chenyilong.cylverify", "versionCode": 1, "versionName": "1.0.0", "label": "$string:app_name", "icon": "$media:icon" } }' > AppScope/app.json5
echo '{ "string": [ { "name": "app_name", "value": "verify" } ] }' > AppScope/resources/base/element/string.json
printf '\x89\x50\x4e\x47\x0d\x0a\x1a\x0a\x00\x00\x00\x0d\x49\x48\x44\x52\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x00\x90\x77\x53\xde\x00\x00\x00\x0c\x49\x44\x41\x54\x78\x9c\x63\xf8\xff\xff\x3f\x00\x05\xfe\x02\xfe\x0d\xef\x46\xb8\x00\x00\x00\x00\x49\x45\x4e\x44\xae\x42\x60\x82' > AppScope/resources/base/media/icon.png
hvigorw="$deveco/tools/hvigor/bin/hvigorw"
ohpm="$deveco/tools/ohpm/bin/ohpm"

if [[ -z "$target" ]]; then
  # cyl_curl depends on cyl-curl-networking by version (as published); here the registry copy is replaced by the sibling module.
  echo '{ "modelVersion": "5.0.0", "dependencies": {}, "overrides": { "cyl-curl-networking": "file:./cyl_cronet" } }' > oh-package.json5
  if [[ "${#modules[@]}" -gt 1 ]]; then "$ohpm" install --all; fi
  for m in "${modules[@]}"; do
    "$hvigorw" --no-daemon --mode module -p "module=$m@default" -p product=default -p buildMode=release assembleHar
  done
  find . -name '*.har' -path '*/build/*'
  echo "work folder: $project"
  exit 0
fi

# ---- Tests on a device ----
hdc=$(command -v hdc || echo "$deveco/sdk/default/openharmony/toolchains/hdc")
server_ip=${CYL_SERVER_IP:-127.0.0.1}
mkdir -p "$work/certs" && cd "$work/certs"
bash "$repo/scripts/verify-ios/make-cert.sh"
# Port 18444: a second server, the target of the redirect across ports (case 16).
server_pids=()
for port in 18443 18444; do
  "$python" -I "$repo/scripts/verify-ios/server.py" "$port" "$work/certs/leaf.pem" "$work/certs/leaf.key" \
    "$work/server-$port.log" ${CYL_SERVER_IP:+"$CYL_SERVER_IP"} &
  server_pids+=($!)
done
# Plain HTTP, loopback only: its /redirect-code answers any status.
"$python" -I "$repo/scripts/verify-ios/httpbin.py" 18445 &
server_pids+=($!)
"$python" -I "$here/stall.py" 18447 "$work/certs/leaf.pem" "$work/certs/leaf.key" &
server_pids+=($!)
# shellcheck disable=SC2329  # called by the EXIT trap
cleanup() {
  kill "${server_pids[@]}" 2>/dev/null || true
  for port in 18443 18444 18445 18447 18448 18449 18450 18451 18452 18453; do "$hdc" -t "$target" fport rm "tcp:$port" "tcp:$port" >/dev/null 2>&1 || true; done
  # On the emulator the list was [Empty] after `fport rm` (2026-12-24); anything left over is listed here.
  echo "-- hdc fport ls after cleanup --"; "$hdc" -t "$target" fport ls 2>/dev/null || true
  "$hdc" -t "$target" uninstall com.chenyilong.cylverify >/dev/null 2>&1 || true
}
trap cleanup EXIT
cd "$project"

# The throwaway CA, as a TypeScript string constant for the tests.
ca_pem=$(awk '{ printf "%s\\n", $0 }' "$work/certs/ca.pem")
echo '{ "modelVersion": "5.0.0", "dependencies": {}, "devDependencies": { "@ohos/hypium": "1.0.21" }, "overrides": { "cyl-curl-networking": "file:./cyl_cronet" } }' > oh-package.json5

scaffold() { # <module> <suite source>: the hypium entry files of one module's ohosTest
  local m=$1 source=$2
  local dir="$project/$1/src/ohosTest"
  mkdir -p "$dir/ets/test" "$dir/ets/testability" "$dir/ets/testrunner" "$dir/resources/base/element" "$dir/resources/base/media"
  # A 1x1 PNG for the start window, and the strings and color module.json5 must refer to.
  printf '\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x06\x00\x00\x00\x1f\x15\xc4\x89\x00\x00\x00\x0aIDAT\x78\x9c\x63\x00\x01\x00\x00\x05\x00\x01\x0d\x0a\x2d\xb4\x00\x00\x00\x00IEND\xae\x42\x60\x82' \
    > "$dir/resources/base/media/icon.png"
  echo '{ "string": [ { "name": "test", "value": "test" } ] }' > "$dir/resources/base/element/string.json"
  echo '{ "color": [ { "name": "start_window", "value": "#FFFFFF" } ] }' > "$dir/resources/base/element/color.json"
  cat > "$dir/module.json5" <<JSON
{ "module": { "name": "${m}_test", "type": "feature", "deviceTypes": [ "default", "tablet", "2in1" ],
    "deliveryWithInstall": true, "installationFree": false,
    "requestPermissions": [ { "name": "ohos.permission.INTERNET" } ],
    "abilities": [ { "name": "TestAbility", "srcEntry": "./ets/testability/TestAbility.ets", "exported": true,
      "startWindowIcon": "\$media:icon", "startWindowBackground": "\$color:start_window",
      "description": "\$string:test", "label": "\$string:test", "launchType": "singleton" } ] } }
JSON
  cp "$here/EngineTests.ets" "$dir/ets/test/EngineTests.ets"
  cp "$here/$source" "$dir/ets/test/Suite.ets"
  # A module's ohosTest imports the module itself by path, not by its own package name (which may not resolve).
  local own=cyl-curl-networking
  [[ "$m" = cyl_curl ]] && own=cyl-curl-networking-engine-curl
  sed -i.bak "s|from '$own';|from '../../../../Index';|" "$dir/ets/test/EngineTests.ets" "$dir/ets/test/Suite.ets"
  rm -f "$dir/ets/test/"*.bak
  printf "import suite from './Suite';\nexport default function testsuite(): void {\n  suite();\n}\n" > "$dir/ets/test/List.test.ets"
  live=false; [[ "${CYL_TEST_LIVE:-}" != 1 ]] || live=true
  slow=false; [[ "${CYL_TEST_SLOW:-}" != 1 ]] || slow=true
  emulator=false; [[ "$target" != 127.0.0.1:* ]] || emulator=true
  printf "export const SERVER_IP: string = '%s';\nexport const CA_PEM: string = '%s';\nexport const LIVE: boolean = %s;\nexport const SLOW: boolean = %s;\nexport const EMULATOR: boolean = %s;\n" \
    "$server_ip" "$ca_pem" "$live" "$slow" "$emulator" \
    > "$dir/ets/test/VerifyConfig.ets"
  cat > "$dir/ets/testability/TestAbility.ets" <<'ETS'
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
  suite=RcpList.test.ets; [[ "$m" = cyl_curl ]] && suite=CurlList.test.ets
  scaffold "$m" "$suite"
done
"$ohpm" install --all

status=0
for m in "${modules[@]}"; do
  echo "== $m =="
  "$hvigorw" --no-daemon --mode module -p "module=$m@ohosTest" -p product=default genOnDeviceTestHap || { status=1; continue; }
  hap=$(find "$m/build" -name '*.hap' | head -1)
  # One bundle name for both test modules: remove the previous one, or its tests run again.
  "$hdc" -t "$target" uninstall com.chenyilong.cylverify >/dev/null 2>&1 || true
  "$hdc" -t "$target" install -r "$hap" || { status=1; continue; }
  # Forward just before the tests: a forward set before the build did not serve them. Remove first: a second one resets connections.
  if [[ -z "${CYL_SERVER_IP:-}" ]]; then
    for port in 18443 18444 18445 18447 18448 18449 18450 18451 18452 18453; do
      "$hdc" -t "$target" fport rm "tcp:$port" "tcp:$port" >/dev/null 2>&1 || true
      "$hdc" -t "$target" rport "tcp:$port" "tcp:$port"
    done
  fi
  "$hdc" -t "$target" shell aa test -b com.chenyilong.cylverify -m "${m}_test" -s unittest OpenHarmonyTestRunner \
    -s timeout "$([[ "${CYL_TEST_SLOW:-}" == 1 ]] && echo 200000 || echo 60000)" | tee "$work/$m.test.log" || true
  grep -E '^OHOS_REPORT_(RESULT|CODE)' "$work/$m.test.log" || true
  grep -q 'Tests run: [1-9][0-9]*, Failure: 0, Error: 0' "$work/$m.test.log" && grep -q 'OHOS_REPORT_CODE: 0' "$work/$m.test.log" \
    || status=1
done
if [[ -n "${CYL_SERVER_IP:-}" ]]; then
  # httpbin.py and stall.py listen on loopback only; these tests return early, which hypium counts as passed.
  echo "-- NOT RUN with CYL_SERVER_IP (no assertion ran) --"
  # A case returns early on its own check or through failsOnceOnHttp2 (defined before the first case).
  awk '/^ *it\(/ { split($0, part, "\047"); name = part[2] }
    name != "" && (/SERVER_IP !== .127\.0\.0\.1./ || /await failsOnceOnHttp2/) { print name }' "$here/CurlList.test.ets"
fi
if [[ "$target" != 127.0.0.1:* ]]; then
  echo "-- NOT RUN without an emulator target (no assertion ran): libcurl_upload_cut_without_port_forwarding_is_sent_again"
fi
if [[ "${CYL_TEST_SLOW:-}" != 1 ]]; then
  echo "-- NOT RUN without CYL_TEST_SLOW=1 (no assertion ran): libcurl_handle_idle_for_two_minutes_is_closed"
fi
if [[ "${CYL_TEST_LIVE:-}" != 1 ]]; then
  echo "-- NOT RUN without CYL_TEST_LIVE=1 (no assertion ran): libcurl_public_host_is_trusted_through_the_system_ca_file libcurl_http3_to_a_public_host"
fi
echo "-- server logs (count of each line) --"
sort "$work"/server-*.log | uniq -c
if grep -q LEAK "$work"/server-*.log; then echo "LEAK found in a server log"; status=1; fi
echo "work folder: $project (exit $status)"
exit $status
