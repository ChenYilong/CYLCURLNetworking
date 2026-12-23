"""Servers that stall, on loopback, for run.sh: <port> accepts and never answers; <port + 1> is HTTP.

On the HTTP port `/host` answers with the Host header, `/stall` sends headers and 1 KB of a longer body and then
nothing, and every other request gets no answer.
"""
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1])


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path == "/host":
            body = (self.headers.get("Host") or "").encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path == "/stall":
            self.send_response(200)
            self.send_header("Content-Length", "100000")
            self.end_headers()
            self.wfile.write(b"x" * 1024)
            self.wfile.flush()
        time.sleep(30)  # longer than every client waits
        self.close_connection = True

    do_GET = do_POST = reply

    def log_message(self, *args):
        """Silences the default access log on stderr."""


# Never accepted: the kernel completes the TCP handshake and nothing ever answers.
silent = socket.socket()
silent.bind(("127.0.0.1", PORT))
silent.listen(16)
server = ThreadingHTTPServer(("127.0.0.1", PORT + 1), Handler)
server.daemon_threads = True
threading.Thread(target=server.serve_forever, daemon=True).start()
threading.Event().wait()
