#!/bin/bash
# Loads every Gradle plugin and library that verify-android/run.sh needs (it compiles the unit and the instrumented
# tests, runs none) before the emulator starts, so that a network error shows up here and not in the test run.
# Up to 3 tries, and only when the log shows a download problem: a compile error fails at once. Tests are never retried.
# Usage: ANDROID_HOME=... JAVA_HOME=<JDK 17> GRADLE=<gradle 8.14> scripts/verify-android/load-dependencies.sh
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp "${TMPDIR:-/tmp}/cyldeps.XXXXXX")
trap 'rm -f "$out"' EXIT
download_problem='Could not (resolve|GET|HEAD|download|get resource)|Read timed out|could not resolve plugin artifact|Connect(ion)? (reset|timed out)|Received status code 5|Premature end|SocketException|UnknownHostException|Remote host terminated'
status=0
for attempt in 1 2 3; do
  status=0
  "$here/run.sh" --compile-only > "$out" 2>&1 || status=$?
  cat "$out"
  [[ "$status" != 0 ]] || { echo "dependencies loaded (try $attempt of 3)"; exit 0; }
  grep -Eq "$download_problem" "$out" || { echo "not a download problem: no second try"; exit "$status"; }
  echo "download problem on try $attempt of 3"
  [[ "$attempt" = 3 ]] || sleep 20
done
exit "$status"
