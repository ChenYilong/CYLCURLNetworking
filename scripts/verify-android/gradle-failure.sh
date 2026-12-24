#!/bin/bash
# Prints why a Gradle run failed, from its saved log: everything from the first "* What went wrong:" (with --continue
# there can be several blocks), at most 200 lines; when there is no such block, the last 80 lines. Prints nothing when
# the exit status is 0. The other verify scripts print only the lines that match a grep, which loses this text.
# Usage: gradle-failure.sh <log file> <gradle exit status>
set -euo pipefail
log=${1:?log file}
status=${2:?gradle exit status}
[[ "$status" != 0 ]] || exit 0
echo "--- why gradle failed (exit $status)"
if grep -q '^\* What went wrong:' "$log"; then
  awk '/^\* What went wrong:/ {on = 1} on' "$log" | head -n 200
else
  echo "no 'What went wrong' block in the log; its last 80 lines:"
  tail -n 80 "$log"
fi
echo "--- end of the gradle failure"
