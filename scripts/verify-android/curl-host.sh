#!/bin/bash
# Runs the libcurl engine's unit tests on this computer: builds cyl_curl_jni.c against the system libcurl
# (not Binaries/android/libcurl) and runs :cylnetworking-curl:testDebugUnitTest with it, against a local MockWebServer.
# Checks the JNI bridge and CYLCurlEngine without an emulator; the Android binary itself needs verify-android/run.sh.
# Usage: ANDROID_HOME=... JAVA_HOME=<JDK 17+> GRADLE=<gradle 8.14> scripts/verify-android/curl-host.sh
# Needs a C compiler and libcurl's headers (Debian/Ubuntu: libcurl4-openssl-dev).
set -euo pipefail
: "${ANDROID_HOME:?}" "${JAVA_HOME:?}" "${GRADLE:?}"
here=$(cd "$(dirname "$0")" && pwd)
android="$here/../../android"
out=$(mktemp -d /tmp/cylverify.XXXXXX)
os=$(uname -s | tr '[:upper:]' '[:lower:]')
ext=so; [[ "$os" = darwin ]] && ext=dylib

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

# The host's libcurl reads http(s)_proxy; the tests' mapped host names (*.cyl.test) must reach the local server.
export NO_PROXY="cyl.test${NO_PROXY:+,$NO_PROXY}" no_proxy="cyl.test${no_proxy:+,$no_proxy}"
status=0
(cd "$android" && "$GRADLE" --no-daemon :cylnetworking-curl:testDebugUnitTest --rerun -PcylCurlHostLib="$out") \
  > "$out/test.log" 2>&1 || status=$?
grep -E "FAILED|^e: |BUILD " "$out/test.log" || true
python3 - "$android/cylnetworking-curl/build/test-results/testDebugUnitTest" <<'PY'
import glob, re, sys
for path in glob.glob(sys.argv[1] + "/*.xml"):
    suite = re.search(r'<testsuite name="([^"]+)" tests="(\d+)" skipped="(\d+)" failures="(\d+)" errors="(\d+)"', open(path).read())
    print("%s: %s tests, %s skipped, %s failures, %s errors" % suite.groups())
PY
echo "work folder: $out (gradle exit $status)"
exit $status
