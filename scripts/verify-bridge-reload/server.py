"""Slow HTTP server and driver of the bridge reload check (run.sh).

For each engine the app boots twice. Boot 1 starts a 15 s call and restarts. Boot 2 starts a 30 s call as its first
call (so it has call number 1 again), then a fast one, cancels the 30 s call after the old one would have ended, and
restarts for the next engine. The server logs whether each slow response was read to its end or the client left.

With --flutter it also runs `flutter run --machine` in that app folder and sends the hot restarts.
"""
import argparse
import json
import subprocess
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
started = time.time()


def log(text):
    print(f"{time.time() - started:7.1f} {text}", flush=True)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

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
            self.reply("ok")
            if query.get("m") == "restart":
                restart.set()
        else:
            self.send_error(404)

    def slow(self, tag, seconds):
        log(f"SLOW {tag} start")
        try:
            self.send_response(200)
            self.send_header("Content-Length", str(seconds))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            for sent in range(seconds):
                time.sleep(1)
                self.wfile.write(b".")
                self.wfile.flush()
            log(f"SLOW {tag} READ TO THE END")
        except OSError:
            log(f"SLOW {tag} CLIENT LEFT after {sent} s")
        self.close_connection = True


def drive_flutter(command, app, serial):
    run = subprocess.Popen([command, "run", "--machine", "-d", serial], cwd=app, stdin=subprocess.PIPE,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    app_id = []

    def read():
        for line in run.stdout:
            line = line.strip()
            if line.startswith("[{"):
                event = json.loads(line)[0]
                params = event.get("params", {})
                if event.get("event") == "app.start":
                    app_id.append(params["appId"])
                elif event.get("event") == "app.log" and params.get("error"):
                    log(f"FLUTTER {params.get('log')}")
                elif "result" in event or "error" in event:
                    log(f"FLUTTER restart answered: {json.dumps(event)[:200]}")
            elif "rror" in line or "BUILD" in line:
                log(f"FLUTTER {line}")

    def send(method, **params):
        run.stdin.write(json.dumps([{"id": 1, "method": method, "params": params}]) + "\n")
        run.stdin.flush()

    threading.Thread(target=read, daemon=True).start()
    while not done.is_set() and run.poll() is None:
        if restart.wait(1) and app_id:
            restart.clear()
            send("app.restart", appId=app_id[0], fullRestart=True)
    if app_id and run.poll() is None:
        send("app.stop", appId=app_id[0])
        time.sleep(3)
    run.kill()
    if not done.is_set():
        log(f"flutter run ended early, exit {run.poll()}")
        done.set()


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--port", type=int, default=18555)
    args.add_argument("--timeout", type=int, default=600)
    args.add_argument("--flutter", help="app folder: run it and hot restart it")
    args.add_argument("--flutter-command", default="flutter")
    args.add_argument("--serial")
    options = args.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", options.port), Handler)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    threading.Timer(options.timeout, lambda: (log("TIMEOUT"), done.set())).start()
    if options.flutter:
        drive_flutter(options.flutter_command, options.flutter, options.serial)
    done.wait()
    time.sleep(2)
    log(f"END boots={boots}")
    sys.stdout.flush()
    import os
    os._exit(0 if boots > 2 * len(ENGINES) else 1)


if __name__ == "__main__":
    main()
