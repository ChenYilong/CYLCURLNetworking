"""Talks to `flutter run --machine` for run.sh (MODE=restart): waits until the app reports its first start, does a full
restart (app.restart with fullRestart) while the slow request is in flight, waits until the second start reports, stops.
It starts no process and takes no argument: restart.sh starts flutter and hands over three open files, so nothing
that is passed in can reach a command or a path.
  fd 3: what flutter prints (read)    fd 4: what flutter reads (write)    fd 5: the log of the local server (read)
Env RESTART_FIRST_SECONDS (default 900) and RESTART_SECOND_SECONDS (default 300) set how long each start may take."""
import json
import os
import sys
import threading
import time

FROM_FLUTTER, TO_FLUTTER, SERVER_LOG = 3, 4, 5
FIRST_SECONDS = float(os.environ.get("RESTART_FIRST_SECONDS", "900"))
SECOND_SECONDS = float(os.environ.get("RESTART_SECOND_SECONDS", "300"))
RESULT_SECONDS = float(os.environ.get("RESTART_RESULT_SECONDS", "30"))
events = {"appId": None, "reply": None, "ended": False}


def seen(text):
    return text in os.pread(SERVER_LOG, 1 << 22, 0).decode("utf-8", "replace")


def wait_for(text, seconds):
    """True once the server log has the text; False after the time, or as soon as flutter has ended without it."""
    deadline = time.time() + seconds
    while time.time() < deadline:
        if seen(text):
            return True
        if events["ended"]:
            return seen(text)
        time.sleep(1)
    return False


def read_output():
    with os.fdopen(FROM_FLUTTER, "r", errors="replace") as lines:
        for line in lines:
            line = line.strip()
            print("flutter:", line[:300], flush=True)
            if not line.startswith("["):
                continue
            try:
                message = json.loads(line)[0]
            except (ValueError, IndexError):
                continue
            if message.get("event") == "app.started":
                events["appId"] = message["params"]["appId"]
            if message.get("id") == 1:
                events["reply"] = message
    events["ended"] = True
    print("flutter ended", flush=True)


reader = threading.Thread(target=read_output, daemon=True)
reader.start()
commands = os.fdopen(TO_FLUTTER, "w")


def send(command):
    try:
        commands.write(json.dumps([command]) + "\n")
        commands.flush()
    except OSError:
        pass  # flutter has ended


def wait_for_app_id():
    """app.started normally comes long before the app reports; this only covers the reader thread being a moment behind."""
    for _ in range(10):
        if events["appId"] is not None or events["ended"]:
            break
        time.sleep(0.5)
    return events["appId"]


def restart_succeeded():
    """The answer of app.restart must come and say code 0; it can come a moment after the second start reports."""
    deadline = time.time() + RESULT_SECONDS
    while events["reply"] is None and not events["ended"] and time.time() < deadline:
        time.sleep(0.5)
    reply = events["reply"]
    result = reply.get("result") if reply else None
    if isinstance(result, dict) and result.get("code") == 0:
        print("restart result:", result)
        return True
    print("app.restart did not succeed:", reply if reply else "no answer")
    return False


status = 1
try:
    if not wait_for("fl-restart-1-started", FIRST_SECONDS):
        print("the first start did not report")
    elif wait_for_app_id() is None:
        print("no app.started event")
    else:
        send({"id": 1, "method": "app.restart", "params": {"appId": events["appId"], "fullRestart": True, "pause": False}})
        if not wait_for("fl-restart-done", SECOND_SECONDS):
            print("the second start did not finish")
        elif restart_succeeded():
            status = 0
finally:
    if events["appId"] is not None:
        send({"id": 2, "method": "app.stop", "params": {"appId": events["appId"]}})
    try:
        commands.close()  # flutter reads end of input
    except OSError:
        pass
    reader.join(5)
sys.exit(status)
