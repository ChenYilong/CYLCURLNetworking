"""Slow HTTP server and driver of the bridge reload check (run.sh).

For each engine the app boots twice. Boot 1 starts a 15 s call and restarts. Boot 2 starts a 30 s call as its first
call (so it has call number 1 again), then a fast one, cancels the 30 s call after the old one would have ended, and
restarts for the next engine. The server logs whether each slow response was read to its end or the client left.

It exits 0 only when, on every engine, the old request and the cancelled one of the new run were both dropped by the
client, the app saw that cancel, and the fast call answered 200.

With --flutter it also sends the hot restarts: stdin is the output of `flutter run --machine` (run.sh starts it), and
stdout carries the commands back to it. The log goes to stderr.
"""
import argparse
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

ENGINES = ["okhttp", "libcurl", "cronet"]
boots = 0
lock = threading.Lock()
done = threading.Event()
restart = threading.Event()
slow_ends = {}  # tag -> True when read to the end, False when the client left
reports = set()
# run.sh writes this line when `flutter run` ends.
FLUTTER_EXITED = "CYL-FLUTTER-EXITED"
started = time.time()


def log(text):
    print(f"{time.time() - started:7.1f} {text}", file=sys.stderr, flush=True)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        """Silent: log() writes what matters, and stdout belongs to flutter."""

    def reply(self, body):
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        global boots
        url = urlparse(self.path)
        query = {k: v[0] for k, v in parse_qs(url.query).items()}
        if url.path == "/next":
            with lock:
                n, boots = boots, boots + 1
            if n >= 2 * len(ENGINES):
                self.reply("done 0")
                done.set()
            else:
                log(f"BOOT engine={ENGINES[n // 2]} run={n % 2 + 1}")
                self.reply(f"{ENGINES[n // 2]} {n % 2 + 1}")
        elif url.path == "/fast":
            log(f"FAST {query.get('tag')}")
            self.reply(f"fast-{query.get('tag')}")
        elif url.path == "/slow":
            self.slow(query["tag"], int(query["s"]))
        elif url.path == "/report":
            log(f"APP {query.get('m')}")
            reports.add(query.get("m"))
            self.reply("ok")
            if query.get("m") == "restart":
                restart.set()
        else:
            self.send_error(404)

    def slow(self, tag, seconds):
        log(f"SLOW {tag} start")
        sent = 0
        try:
            self.send_response(200)
            self.send_header("Content-Length", str(seconds))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            for sent in range(seconds):
                time.sleep(1)
                self.wfile.write(b".")
                self.wfile.flush()
            slow_ends[tag] = True
            log(f"SLOW {tag} READ TO THE END")
        except OSError:
            slow_ends[tag] = False
            log(f"SLOW {tag} CLIENT LEFT after {sent} s")
        self.close_connection = True


def flutter_event(line, app_id):
    """One line of `flutter run --machine`: keeps the app id, logs errors and the answers to the restarts."""
    if not line.startswith("[{"):
        if "rror" in line or "BUILD" in line:
            log(f"FLUTTER {line}")
        return
    event = json.loads(line)[0]
    params = event.get("params", {})
    if event.get("event") == "app.start":
        app_id.append(params["appId"])
    elif event.get("event") == "app.log" and params.get("error"):
        log(f"FLUTTER {params.get('log')}")
    elif "result" in event or "error" in event:
        log(f"FLUTTER restart answered: {json.dumps(event)[:200]}")


def send(method, **params):
    print(json.dumps([{"id": 1, "method": method, "params": params}]), flush=True)


def drive_flutter():
    app_id = []

    def read():
        for line in sys.stdin:
            if line.strip() == FLUTTER_EXITED:
                break
            flutter_event(line.strip(), app_id)
        if not done.is_set():
            log("flutter run ended early")
            done.set()

    threading.Thread(target=read, daemon=True).start()
    while not done.is_set():
        if restart.wait(1) and app_id:
            restart.clear()
            send("app.restart", appId=app_id[0], fullRestart=True)
    if app_id:
        send("app.stop", appId=app_id[0])


def problems():
    """What the run did not show; empty when both bridges dropped their calls and the new run worked."""
    found = []
    for engine in ENGINES:
        for tag in (f"old-{engine}", f"new-{engine}"):
            if tag not in slow_ends:
                found.append(f"{tag}: the slow request never started or never ended")
            elif slow_ends[tag]:
                found.append(f"{tag}: the slow request was read to its end")
        # A request that is not cancelled can also end because the app stops, so the app has to see the cancel.
        if f"new-{engine} failed canceled" not in reports:
            found.append(f"new-{engine}: the app did not see its cancel")
        if f"fast-{engine} 200 fast-{engine}" not in reports:
            found.append(f"fast-{engine}: the fast call is missing or not 200")
    return found


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--port", type=int, default=18555)
    args.add_argument("--timeout", type=int, default=600)
    args.add_argument("--flutter", action="store_true", help="hot restart the app of `flutter run --machine`")
    options = args.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", options.port), Handler)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    threading.Timer(options.timeout, lambda: (log("TIMEOUT"), done.set())).start()
    if options.flutter:
        drive_flutter()
    done.wait()
    time.sleep(3)
    found = problems()
    for problem in found:
        log(f"FAIL {problem}")
    log(f"END boots={boots} problems={len(found)}")
    sys.stderr.flush()
    os._exit(1 if found or boots <= 2 * len(ENGINES) else 0)


if __name__ == "__main__":
    main()
