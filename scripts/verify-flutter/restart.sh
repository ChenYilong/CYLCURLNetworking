#!/bin/bash
# The hot restart check of run.sh (MODE=restart), in the app folder: starts `flutter run --machine` and lets restart.py talk
# to it through two named pipes, so restart.py itself starts no process. Ends flutter in every case.
# Usage: restart.sh <flutter command> <simulator UDID> <server log> <EXPECTED_ENGINE> <port>
# Pipe order: flutter opens to-flutter (reading) and then from-flutter (writing); this script opens them in the same order
# (writing, then reading), so neither side waits for the other for ever. Needs bash 3.2 only (no coproc, no empty arrays).
set -euo pipefail
flutter=${1:?flutter command}
udid=${2:?simulator UDID}
log=${3:?server log}
engine=${4:?EXPECTED_ENGINE}
port=${5:?port}
here=$(cd "$(dirname "$0")" && pwd)
pipes=$(mktemp -d /tmp/cylpipes.XXXXXX)
to_flutter="$pipes/to-flutter"
from_flutter="$pipes/from-flutter"
mkfifo "$to_flutter" "$from_flutter"
# Empty until the process starts: `kill -0 ""` fails, where pid 0 would signal the whole process group of this script.
flutter_pid=
python_pid=

# On every way out, and a second Ctrl-C or TERM may not stop it half way: first ignore both signals. Then end restart.py, let
# flutter leave on its own for 5 s (app.stop, end of input), end it, and remove the pipes.
trap '
  trap "" INT TERM
  kill "$python_pid" 2> /dev/null || true
  wait "$python_pid" 2> /dev/null || true
  for _ in 1 2 3 4 5; do kill -0 "$flutter_pid" 2> /dev/null || break; sleep 1; done
  if kill -0 "$flutter_pid" 2> /dev/null; then
    kill "$flutter_pid" 2> /dev/null || true
    sleep 1
    kill -9 "$flutter_pid" 2> /dev/null || true
  fi
  wait "$flutter_pid" 2> /dev/null || true
  rm -rf "$pipes"
' EXIT
trap 'exit 130' INT TERM

: >> "$log"   # the server may not have written to it yet
"$flutter" run --machine -d "$udid" -t lib/main.dart "--dart-define=EXPECTED_ENGINE=$engine" "--dart-define=PORT=$port" \
  < "$to_flutter" > "$from_flutter" 2>&1 &
flutter_pid=$!
exec 4> "$to_flutter"
exec 3< "$from_flutter"
exec 5< "$log"
# In the background and waited for: bash runs a trap (TERM, Ctrl-C) as soon as `wait` is interrupted, not after restart.py.
python3 -I "$here/restart.py" &
python_pid=$!
status=0
wait "$python_pid" || status=$?
exec 4>&-
exit "$status"
