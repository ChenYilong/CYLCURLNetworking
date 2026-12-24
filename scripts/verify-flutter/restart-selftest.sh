#!/bin/bash
# Checks restart.sh and restart.py against a stand-in for flutter that speaks the machine protocol, so no simulator is needed.
# Usage: scripts/verify-flutter/restart-selftest.sh. Runs: a good one; flutter that dies at once (must fail fast, not after
# the first-start time); a first start that never reports; a second start that never reports. After each: the exit code, the
# reason text, the time, and no process of the stand-in left. Also: app.restart that answers with code 1 or not at all
# (the check must fail); flutter that ignores app.stop and the end of input (restart.sh must end it); TERM sent to restart.sh
# while it waits for the first start (it must end at once), and twice during its cleanup (the cleanup must finish).
# No pipe folder may be left in /tmp either. Takes about 1 minute.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylselftest.XXXXXX)
trap 'rm -rf "$work"' EXIT
fake="$work/fake-flutter"
cat > "$fake" <<'FAKE'
#!/bin/bash
# FAKE_MODE: good | dies | no-first-report | no-second-report | ignores-stop | restart-fails | no-restart-result.
# Appends to the server log (FAKE_LOG) as the app would; `stop` is logged when app.stop arrives.
echo "fake flutter: $*"
[[ "$FAKE_MODE" != dies ]] || { echo "fake flutter: no device"; exit 3; }
echo '[{"event":"app.started","params":{"appId":"fake-app"}}]'
[[ "$FAKE_MODE" == no-first-report ]] || echo "A GET /fl-restart-1-started-close" >> "$FAKE_LOG"
while read -r line; do
  case "$line" in
    *app.restart*)
      case "$FAKE_MODE" in
        restart-fails) echo '[{"id":1,"result":{"code":1,"message":"restart failed"}}]' ;;
        no-restart-result) ;;
        *) echo '[{"id":1,"result":{"code":0,"message":""}}]' ;;
      esac
      [[ "$FAKE_MODE" == no-second-report ]] || echo "A GET /fl-restart-done-2-close" >> "$FAKE_LOG"
      ;;
    *app.stop*) echo "stop" >> "$FAKE_LOG"; [[ "$FAKE_MODE" != ignores-stop ]] || while true; do sleep 1; done; exit 0 ;;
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
  FAKE_MODE=$mode FAKE_LOG="$work/server.log" RESTART_FIRST_SECONDS=20 RESTART_SECOND_SECONDS=8 RESTART_RESULT_SECONDS=3 \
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
run restart-fails restart-fails 1 "app.restart did not succeed" 15
run no-restart-result no-restart-result 1 "app.restart did not succeed: no answer" 15

pipes_left() { (ls -d /tmp/cylpipes.* 2> /dev/null || true) | wc -l | tr -d ' '; }
# signalled <name> <FAKE_MODE> <signal time: first-start | cleanup> <longest seconds>
signalled() {
  local name=$1 mode=$2 when=$3 longest=$4 pid begin seconds left pipes_before
  : > "$work/server.log"
  pipes_before=$(pipes_left)
  begin=$(date +%s)
  FAKE_MODE=$mode FAKE_LOG="$work/server.log" RESTART_FIRST_SECONDS=300 RESTART_SECOND_SECONDS=300 \
    "$here/restart.sh" "$fake" udid "$work/server.log" Cronet 18443 > "$work/$name.out" 2>&1 &
  pid=$!
  if [[ "$when" == cleanup ]]; then
    for _ in $(seq 60); do grep -q '^stop$' "$work/server.log" && break; sleep 0.5; done   # app.stop: the cleanup starts
    sleep 1
  else
    sleep 3
  fi
  kill -TERM "$pid"
  [[ "$when" != cleanup ]] || { sleep 1; kill -TERM "$pid"; }
  wait "$pid" || true
  seconds=$(($(date +%s) - begin))
  left=$( (pgrep -f "$fake" || true) | wc -l | tr -d ' ')
  if [[ "$left" == 0 && "$(pipes_left)" == "$pipes_before" && "$seconds" -le "$longest" ]]; then
    echo "ok   $name: ended in ${seconds}s, no process or pipe folder left"
  else
    echo "FAIL $name: ${seconds}s (at most $longest), $left process(es) left, pipe folders $(pipes_left) (before: $pipes_before):"
    cat "$work/$name.out"
    failed=1
  fi
}
signalled term-first-start no-first-report first-start 25
signalled term-twice-in-cleanup ignores-stop cleanup 40
[[ "$failed" == 0 ]] && echo "restart-selftest PASSED"
exit "$failed"
