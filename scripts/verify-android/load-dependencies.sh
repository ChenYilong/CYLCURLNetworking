#!/bin/bash
# Loads the Gradle plugins and libraries that verify-android/run.sh needs, before the emulator starts, so that a network
# error shows up here and not in the test run. It uses `run.sh --load-only`: that compiles the unit tests and the
# instrumented tests and starts no test task. Up to 3 tries. A try is repeated only when Gradle's own failure text
# ("What went wrong", printed by gradle-failure.sh) names a download problem, never because of other lines of the log.
# With CYL_VERIFY_WORK set, run.sh reuses that folder and its build output, so the test run does not compile again.
# Usage: ANDROID_HOME=... JAVA_HOME=<JDK 17> GRADLE=<gradle 8.14> [CYL_VERIFY_WORK=<folder>] scripts/verify-android/load-dependencies.sh
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp "${TMPDIR:-/tmp}/cyldeps.XXXXXX")
trap 'rm -f "$out"' EXIT
download_problem='Could not (resolve|GET|HEAD|download|get resource)|Read timed out|could not resolve plugin artifact|Connect(ion)? (reset|timed out)|Received status code 5|Premature end|SocketException|UnknownHostException|Remote host terminated'
status=0
for attempt in 1 2 3; do
  status=0
  "$here/run.sh" --load-only > "$out" 2>&1 || status=$?
  cat "$out"
  [[ "$status" != 0 ]] || { echo "dependencies loaded (try $attempt of 3)"; exit 0; }
  sed -n '/^--- why gradle failed/,/^--- end of the gradle failure/p' "$out" | grep -Eq "$download_problem" ||
    { echo "not a download problem: no second try"; exit "$status"; }
  echo "download problem on try $attempt of 3"
  [[ "$attempt" = 3 ]] || sleep 20
done
exit "$status"
