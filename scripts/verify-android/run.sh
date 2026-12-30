#!/bin/bash
# Verifies cylcronet, cyllocalproxy and the OkHttp, libcurl and Cronet engines on an Android emulator against a local TLS server.
# Usage: ANDROID_HOME=... JAVA_HOME=<JDK 17> GRADLE=<gradle 8.14> scripts/verify-android/run.sh <emulator serial>
# Env CYL_TEST_LIVE=1 also runs the tests that need a public host (HTTP/3). CYL_TEST_DNS_HANG=1 runs the test of a lookup
# that hangs, on an emulator started with a resolver that does not answer (-dns-server 10.255.255.1). CYL_TEST_SLOW=1 also
# runs the test of the pool's idle limit, which takes two minutes.
#        ... scripts/verify-android/run.sh --compile-only   (no emulator: runs the unit tests, builds the instrumented tests)
#        ... scripts/verify-android/run.sh --load-only      (no emulator, no test: compiles both kinds of tests and loads the libraries
#             that the emulator run needs; used by load-dependencies.sh)
# Env CYL_TEST_ABI=<abi> puts only that ABI into the test APKs (armeabi-v7a on an x86 image that translates ARM).
# Env CYL_VERIFY_WORK=<folder> reuses that folder (and its build output) instead of a new one.
set -euo pipefail
compile_only=false
load_only=false
if [[ "${1:-}" = --load-only ]]; then compile_only=true; load_only=true
elif [[ "${1:-}" = --compile-only ]]; then compile_only=true; else export ANDROID_SERIAL=${1:?emulator serial}; fi
: "${ANDROID_HOME:?}" "${JAVA_HOME:?}" "${GRADLE:?}"
here=$(cd "$(dirname "$0")" && pwd)
if [[ -n "${CYL_VERIFY_WORK:-}" ]]; then work=$CYL_VERIFY_WORK; mkdir -p "$work"; else work=$(mktemp -d "${TMPDIR:-/tmp}/cylverify.XXXXXX"); fi # Windows: a path with a space loses libcylcurl.so from the APK
rsync -a --exclude '._*' --exclude .git --exclude build --exclude .gradle "$here/../../android" "$here/../../Binaries" "$here/../../third-party-licenses" "$work/"
cd "$work"
"$here/../verify-ios/make-cert.sh"

for module in cylcronet cyllocalproxy cylnetworking cylnetworking-curl cylnetworking-cronet; do
  dir="android/$module/src/androidTest"
  mkdir -p "$dir/java" "$dir/res/raw" "$dir/res/xml"
  cp ca.pem "$dir/res/raw/cylca.pem"
  cat > "$dir/res/xml/nsc.xml" <<'XML'
<network-security-config>
  <base-config><trust-anchors><certificates src="system"/><certificates src="@raw/cylca"/></trust-anchors></base-config>
</network-security-config>
XML
  cat > "$dir/AndroidManifest.xml" <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
  <uses-permission android:name="android.permission.INTERNET"/>
  <application android:networkSecurityConfig="@xml/nsc">ACTIVITY</application>
</manifest>
XML
  activity=""
  if [[ "$module" = cyllocalproxy ]]; then activity='<activity android:name="com.chenyilong.cyllocalproxy.HostActivity"/>'; fi
  sed -i.bak "s|ACTIVITY|$activity|" "$dir/AndroidManifest.xml" && rm "$dir/AndroidManifest.xml.bak"
  cat >> "android/$module/build.gradle.kts" <<'KTS'

android.defaultConfig.testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
// Without it a test APK of minSdk 21 gets the system's "review permissions" screen over its Activity.
android.testOptions.targetSdk = 35
dependencies {
    "androidTestImplementation"("androidx.test:runner:1.6.2")
    "androidTestImplementation"("junit:junit:4.13.2")
}
configurations.configureEach { resolutionStrategy.deactivateDependencyLocking() }
// A failed unit test prints its whole exception: the CI log is all that is kept of a run.
tasks.withType<Test>().configureEach {
    testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
}
KTS
  if [[ -n "${CYL_TEST_ABI:-}" ]]; then
    printf '\nandroid.defaultConfig.ndk.abiFilters.apply { clear(); add("%s") }\n' "$CYL_TEST_ABI" >> "android/$module/build.gradle.kts"
  fi
done
cp "$here/CronetVerifyTest.kt" android/cylcronet/src/androidTest/java/
cp "$here/ProxyVerifyTest.kt" android/cyllocalproxy/src/androidTest/java/
cp "$here/OkHttpEngineVerifyTest.kt" android/cylnetworking/src/androidTest/java/
cp "$here/CurlEngineVerifyTest.kt" "$here/CurlBridgeVerifyTest.kt" android/cylnetworking-curl/src/androidTest/java/
# CurlBridgeVerifyTest runs its servers on the device.
cat >> android/cylnetworking-curl/build.gradle.kts <<'KTS'
dependencies {
    "androidTestImplementation"("com.squareup.okhttp3:mockwebserver3:$okhttpVersion")
    "androidTestImplementation"("com.squareup.okhttp3:okhttp-tls:$okhttpVersion")
}
android.packaging.resources.excludes += "META-INF/**"
KTS
for module in cylnetworking cylnetworking-curl cylnetworking-cronet; do
  cp "$here/EngineVerifyCases.kt" "android/$module/src/androidTest/java/"
done
cp "$here/CronetEngineVerifyTest.kt" android/cylnetworking-cronet/src/androidTest/java/

if [[ "$compile_only" = true ]]; then
  status=0
  tasks=(testDebugUnitTest assembleDebugAndroidTest)
  init=()
  if [[ "$load_only" = true ]]; then
    tasks=(compileDebugUnitTestSources assembleDebugAndroidTest cylLoadUnifiedTestPlatform)
    init=(-I "$here/load-utp.init.gradle")
  fi
  (cd android && "$GRADLE" --no-daemon --continue ${init[@]+"${init[@]}"} "${tasks[@]}") > "$work/test.log" 2>&1 || status=$?
  grep -E "FAILED|^e: |BUILD " "$work/test.log" || true
  grep -A15 " FAILED$" "$work/test.log" || true   # the exception under each failed test
  "$here/gradle-failure.sh" "$work/test.log" "$status"
  echo "work folder: $work (gradle exit $status, compile only: nothing ran on a device)"
  exit $status
fi

python3 "$here/../verify-ios/server.py" 18443 leaf.pem leaf.key server.log &
server=$!
trap 'kill $server' EXIT

status=0
(cd android && "$GRADLE" --no-daemon --continue testDebugUnitTest connectedDebugAndroidTest \
  -Pandroid.testInstrumentationRunnerArguments.serverIp=10.0.2.2 \
  -Pandroid.testInstrumentationRunnerArguments.live="${CYL_TEST_LIVE:-0}" \
  -Pandroid.testInstrumentationRunnerArguments.dnsHang="${CYL_TEST_DNS_HANG:-0}" \
  -Pandroid.testInstrumentationRunnerArguments.slow="${CYL_TEST_SLOW:-0}") > "$work/test.log" 2>&1 || status=$?
grep -E "FAILED|Exception:|AssertionError|Tests on |Finished [0-9]+ tests|^e: |BUILD " "$work/test.log" || true
grep -A15 " FAILED$" "$work/test.log" || true   # the exception under each failed test
"$here/gradle-failure.sh" "$work/test.log" "$status"
# Skipped tests do not show in Gradle's summary: print each module's counts, and the skipped test names.
python3 -I - "$work/android" <<'PY'
import glob, sys
import xml.etree.ElementTree as ET
for path in sorted(glob.glob(sys.argv[1] + "/*/build/outputs/androidTest-results/connected/**/*.xml", recursive=True)):
    suite = ET.parse(path).getroot()
    print("androidTest %s: %s tests, %s failures, %s errors, %s skipped" % (
        suite.get("name"), suite.get("tests"), suite.get("failures"), suite.get("errors"), suite.get("skipped")))
    for case in suite.iter("testcase"):
        if case.find("skipped") is not None:
            print("  skipped:", case.get("name"))
PY
echo "--- server log"
sort "$work/server.log" | uniq -c
echo "work folder: $work (gradle exit $status)"
exit $status
