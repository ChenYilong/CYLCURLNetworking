#!/bin/bash
# Runs a Gradle command and tries it again, up to 3 times, only when a library or plugin could not be downloaded
# (Maven Central answers 429 "Too Many Requests" to a busy runner). The rule is Gradle's own failure text ("What went
# wrong", cut out of the log by gradle-failure.sh) matching a download problem: a status code 429 or 5xx, a timeout, a
# dropped connection or an unknown host. It is never decided from other lines of the log, and a log with no such block
# (a crash before Gradle starts, a command that is not Gradle) is never repeated, so a failed test, a compile error or a
# library that does not exist (404) fails at once and is not run again. A pause grows between the tries
# (CYL_LOAD_PAUSE seconds, 30 by default, times the number of the try). When every try fails, the last reason is printed
# again at the end.
# Without a command it loads what verify-android/run.sh needs before the emulator starts (`run.sh --load-only`: it
# compiles the unit tests and the instrumented tests and starts no test task). With CYL_VERIFY_WORK set, run.sh then
# reuses that folder and its build output, so the test run does not compile again.
# Put only commands in front of the real work (a load step, a build, a publish); Gradle skips what a failed try already
# finished, but a task that always runs (`--rerun`) would run again.
# Usage: ANDROID_HOME=... JAVA_HOME=<JDK 17> GRADLE=<gradle 8.14> [CYL_VERIFY_WORK=<folder>] scripts/verify-android/load-dependencies.sh
#        [CYL_LOAD_PAUSE=<seconds>] scripts/verify-android/load-dependencies.sh -- <command> [<argument>...]
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [[ "${1:-}" = -- ]]; then
  shift
  [[ "$#" -gt 0 ]] || { echo "load-dependencies.sh: a command is missing after --" >&2; exit 2; }
  command=("$@")
else
  command=("$here/run.sh" --load-only)
fi
pause=${CYL_LOAD_PAUSE:-30}
[[ "$pause" =~ ^[0-9]+$ ]] || { echo "load-dependencies.sh: CYL_LOAD_PAUSE must be a number of seconds, not '$pause'" >&2; exit 2; }
tries=3
out=$(mktemp "${TMPDIR:-/tmp}/cyldeps.XXXXXX")
trap 'rm -f "$out"' EXIT
# 404 is not here on purpose: a library that does not exist does not appear on a second try.
download_problem='Received status code (429|5[0-9][0-9])|Too Many Requests|Read timed out|Connect(ion)? timed out|Connection (reset|refused)|SocketException|SocketTimeoutException|UnknownHostException|Name or service not known|Temporary failure in name resolution|Premature end|Unexpected end of file from server|Remote host terminated|Software caused connection abort|Broken pipe|SSLHandshakeException'
status=0
reason=""
for ((attempt = 1; attempt <= tries; attempt++)); do
  status=0
  "${command[@]}" 2>&1 | tee "$out" || status=${PIPESTATUS[0]}
  [[ "$status" != 0 ]] || { echo "ok on try $attempt of $tries"; exit 0; }
  if grep -q '^--- why gradle failed' "$out"; then
    # run.sh printed it already.
    reason=$(sed -n '/^--- why gradle failed/,/^--- end of the gradle failure/p' "$out")
  else
    reason=$("$here/gradle-failure.sh" "$out" "$status")
    printf '%s\n' "$reason"
  fi
  printf '%s\n' "$reason" | grep -q '^\* What went wrong:' ||
    { echo "no 'What went wrong' block in the Gradle log: no second try (exit $status)"; exit "$status"; }
  printf '%s\n' "$reason" | grep -Eq "$download_problem" ||
    { echo "not a download problem: no second try (exit $status)"; exit "$status"; }
  echo "download problem on try $attempt of $tries"
  [[ "$attempt" = "$tries" ]] || { echo "waiting $((pause * attempt)) s before try $((attempt + 1))"; sleep "$((pause * attempt))"; }
done
echo "still a download problem after $tries tries (exit $status); Gradle's reason of the last try:"
printf '%s\n' "$reason"
exit "$status"
