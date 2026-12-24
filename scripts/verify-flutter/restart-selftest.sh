#!/bin/bash
# Checks restart.sh and restart.py against a stand-in for flutter that speaks the machine protocol, so no simulator is needed.
# Usage: scripts/verify-flutter/restart-selftest.sh. Five runs: a good one; flutter that dies at once (must fail fast, not after
# the first-start time); a first start that never reports; a second start that never reports. After each: the exit code, the
# reason text, the time, and no process of the stand-in left. A fifth run has flutter ignore app.stop and the end of input:
# restart.sh must end it. Takes about 45 seconds.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylselftest.XXXXXX)
trap 'rm -rf "$work"' EXIT
fake="$work/fake-flutter"
cat > "$fake" <<'FAKE'
#!/bin/bash
# FAKE_MODE: good | dies | no-first-report | no-second-report | ignores-stop. Appends to the server log (FAKE_LOG) as the app would.
echo "fake flutter: $*"
[[ "$FAKE_MODE" != dies ]] || { echo "fake flutter: no device"; exit 3; }
echo '[{"event":"app.started","params":{"appId":"fake-app"}}]'
[[ "$FAKE_MODE" == no-first-report ]] || echo "A GET /fl-restart-1-started-close" >> "$FAKE_LOG"
while read -r line; do
  case "$line" in
    *app.restart*)
      echo '[{"id":1,"result":{"code":0,"message":""}}]'
      [[ "$FAKE_MODE" == no-second-report ]] || echo "A GET /fl-restart-done-2-close" >> "$FAKE_LOG"
      ;;
    *app.stop*) [[ "$FAKE_MODE" != ignores-stop ]] || while true; do sleep 1; done; exit 0 ;;
  esac
done
FAKE
chmod +x "$fake"

failed=0
# run <name> <FAKE_MODE> <expected exit> <expected text in the output> <longest seconds>
run() {
  local name=$1 mode=$2 want=$3 text=$4 longest=$5 begin code=0 seconds left
  : > "$work/server.log"
  begin=$(date +%s)
  FAKE_MODE=$mode FAKE_LOG="$work/server.log" RESTART_FIRST_SECONDS=20 RESTART_SECOND_SECONDS=8 \
    "$here/restart.sh" "$fake" udid "$work/server.log" Cronet 18443 > "$work/$name.out" 2>&1 || code=$?
  seconds=$(($(date +%s) - begin))
  left=$( (pgrep -f "$fake" || true) | wc -l | tr -d ' ')
  if [[ "$code" == "$want" && "$left" == 0 && "$seconds" -le "$longest" ]] && grep -q "$text" "$work/$name.out"; then
    echo "ok   $name: exit $code in ${seconds}s, no process left"
  else
    echo "FAIL $name: exit $code (want $want), ${seconds}s (at most $longest), $left process(es) left, text \"$text\":"
    cat "$work/$name.out"
    failed=1
  fi
}
run good good 0 "restart result: {'code': 0" 15
run flutter-dies dies 1 "the first start did not report" 8
run no-first-report no-first-report 1 "the first start did not report" 40
run no-second-report no-second-report 1 "the second start did not finish" 40
run ignores-stop ignores-stop 0 "restart result: {'code': 0" 20
[[ "$failed" == 0 ]] && echo "restart-selftest PASSED"
exit "$failed"
