"""Drives `flutter run --machine` for run.sh (MODE=restart): waits until the app reports its first start, does a full
restart (app.restart with fullRestart) while the slow request is in flight, waits until the second start reports, stops.
Usage: restart.py <flutter> <simulator UDID> <server log> <EXPECTED_ENGINE> <port>; the working directory is the app."""
import json
import subprocess
import sys
import threading
import time

FLUTTER, UDID, LOG, ENGINE, PORT = sys.argv[1:6]


def seen(text):
    try:
        with open(LOG) as f:
            return text in f.read()
    except FileNotFoundError:
        return False


def wait_for(text, seconds):
    deadline = time.time() + seconds
    while time.time() < deadline:
        if seen(text):
            return True
        time.sleep(1)
    return False


process = subprocess.Popen(
    [FLUTTER, "run", "--machine", "-d", UDID, "-t", "lib/main.dart",
     f"--dart-define=EXPECTED_ENGINE={ENGINE}", f"--dart-define=PORT={PORT}"],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
events = {"appId": None, "restart": None}


def read_output():
    for line in process.stdout:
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
        if message.get("id") == 1 and "result" in message:
            events["restart"] = message["result"]


threading.Thread(target=read_output, daemon=True).start()


def send(command):
    process.stdin.write(json.dumps([command]) + "\n")
    process.stdin.flush()


status = 1
try:
    if not wait_for("fl-restart-1-started", 900):
        print("the first start did not report")
    elif events["appId"] is None:
        print("no app.started event")
    else:
        send({"id": 1, "method": "app.restart", "params": {"appId": events["appId"], "fullRestart": True, "pause": False}})
        if not wait_for("fl-restart-done", 300):
            print("the second start did not finish")
        else:
            print("restart result:", events["restart"])
            status = 0
finally:
    if events["appId"] is not None:
        send({"id": 2, "method": "app.stop", "params": {"appId": events["appId"]}})
    time.sleep(3)
    process.terminate()
sys.exit(status)
