#!/bin/bash
# Runs the libcurl engine's unit tests on this computer: builds cyl_curl_jni.c against the system libcurl
# (not Binaries/android/libcurl) and runs :cylnetworking-curl:testDebugUnitTest with it, against a local MockWebServer.
# Checks the JNI bridge and CYLCurlEngine without an emulator; the Android binary itself needs verify-android/run.sh.
# Usage: ANDROID_HOME=... JAVA_HOME=<JDK 17+> GRADLE=<gradle 8.14> scripts/verify-android/curl-host.sh
# Needs a C compiler and libcurl's headers (Debian/Ubuntu: libcurl4-openssl-dev), or the pinned curl of scripts/host-curl.sh
# (CI: env CYL_HOST_CURL_DIR, PATH and LD_LIBRARY_PATH as that script says; then host-curl-check.sh fails on any other libcurl).
set -euo pipefail
: "${ANDROID_HOME:?}" "${JAVA_HOME:?}" "${GRADLE:?}"
here=$(cd "$(dirname "$0")" && pwd)
android="$here/../../android"
out=$(mktemp -d /tmp/cylverify.XXXXXX)
os=$(uname -s | tr '[:upper:]' '[:lower:]')
ext=so; [[ "$os" = darwin ]] && ext=dylib

# Which libcurl this is; with CYL_HOST_CURL_DIR set (scripts/host-curl.sh) it must be the pinned build.
"$here/../host-curl-check.sh"
# Apple's curl-config prints unexpanded @...@ placeholders for the flags.
cflags=$(curl-config --cflags)
libs=$(curl-config --libs)
case "$cflags $libs" in
  *@*) cflags="" libs="-lcurl" ;;
  *) ;;
esac

# The bridge must have the JVM's architecture (an x86_64 JDK on Apple silicon cannot load an arm64 library).
arch_flags=()
if [[ "$os" = darwin ]]; then
  jvm_archs=$(lipo -archs "$JAVA_HOME/bin/java" 2>/dev/null || true)
  case " $jvm_archs " in
    *" arm64 "*) ;;
    *" x86_64 "*) arch_flags=(-arch x86_64) ;;
    *) ;;
  esac
fi

# The flags are several words on purpose.
# shellcheck disable=SC2086
cc ${arch_flags[@]+"${arch_flags[@]}"} -shared -fPIC -Wall -Wextra -Werror -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/$os" \
  "$android/cylnetworking-curl/src/main/cpp/cyl_curl_jni.c" $cflags $libs \
  -o "$out/libcylcurljni.$ext"
"$here/../host-curl-check.sh" "$out/libcylcurljni.$ext"

# The host's libcurl reads http(s)_proxy; the tests' mapped host names (*.cyl.test) must reach the local server.
export NO_PROXY="cyl.test${NO_PROXY:+,$NO_PROXY}" no_proxy="cyl.test${no_proxy:+,$no_proxy}"
status=0
(cd "$android" && "$GRADLE" --no-daemon :cylnetworking-curl:testDebugUnitTest --rerun -PcylCurlHostLib="$out") \
  > "$out/test.log" 2>&1 || status=$?
grep -E "FAILED|^e: |BUILD " "$out/test.log" || true
"$(dirname "$0")/gradle-failure.sh" "$out/test.log" "$status"
python3 - "$android/cylnetworking-curl/build/test-results/testDebugUnitTest" <<'PY' || status=1
import glob, re, sys
engine_skipped = None
for path in glob.glob(sys.argv[1] + "/*.xml"):
    suite = re.search(r'<testsuite name="([^"]+)" tests="(\d+)" skipped="(\d+)" failures="(\d+)" errors="(\d+)"', open(path).read())
    print("%s: %s tests, %s skipped, %s failures, %s errors" % suite.groups())
    if suite.group(1).endswith(".CYLCurlEngineTest"):
        engine_skipped = int(suite.group(3))
# The engine tests skip themselves when the library does not load, which Gradle reports as success.
if engine_skipped != 0:
    sys.exit("FAIL: CYLCurlEngineTest %s" % ("did not run" if engine_skipped is None else "skipped %d tests" % engine_skipped))
PY
echo "work folder: $out (gradle exit $status)"
exit $status
