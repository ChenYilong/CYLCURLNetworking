"""Local TLS server for run.sh: answers `A:<request body length>` on 127.0.0.1, `B:...` on ::1, and logs SNIs."""
import gzip
import socket
import ssl
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT, CERT, KEY, LOG = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]


def log(line):
    with open(LOG, "a") as f:
        f.write(line + "\n")


def handler(name):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def reply(self):
            length = int(self.headers.get("Content-Length") or 0)
            received = self.rfile.read(length)
            log(f"{name} {self.command} {self.path} host={self.headers.get('Host')} ua={self.headers.get('User-Agent')}")
            if "resolve" in self.headers or "connectTo" in self.headers:
                log(f"{name} LEAK {self.path}")
            if self.path.startswith("/redirect"):
                self.send_response(302)
                self.send_header("Location", "/after-redirect-close")
                body = b""
            elif self.path.startswith("/h2login"):
                self.send_response(302)
                self.send_header("set-cookie", "lower=1; Path=/")
                self.send_header("location", "/get-cookie")
                body = b""
            elif self.path.startswith("/login"):
                self.send_response(302)
                self.send_header("Set-Cookie", "first=1; Expires=Wed, 09 Jun 2100 10:18:14 GMT; Path=/")
                self.send_header("Set-Cookie", "second=2; Path=/")
                self.send_header("Location", "/get-cookie")
                body = b""
            elif self.path.startswith("/status503"):
                self.send_response(503)
                body = b"busy"
            elif self.path.startswith("/status404"):
                self.send_response(404)
                body = b"missing"
            else:
                if self.path.startswith("/slow"):
                    time.sleep(5)
                self.send_response(200)
                body = self.route(received) or f"{name}:{len(received)}".encode()
            if "close" in self.path:
                self.send_header("Connection", "close")
                self.close_connection = True
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def route(self, received):
            """Bodies for the Alamofire checks; None for every other path."""
            if self.path.startswith("/json"):
                return f'{{"server":"{name}","length":{len(received)}}}'.encode()
            if self.path.startswith("/echo"):
                return received
            if self.path.startswith("/big"):
                return b"x" * 1_000_000
            if self.path.startswith("/lower"):
                self.send_header("x-lower-case", "yes")
            if self.path.startswith("/set-cookie"):
                self.send_header("Set-Cookie", "session=cyl; Path=/; Secure")
            if self.path.startswith("/get-cookie"):
                return (self.headers.get("Cookie") or "none").encode()
            if self.path.startswith("/gzip"):
                self.send_header("Content-Encoding", "gzip")
                return gzip.compress(b"hello gzip")
            return None

        do_GET = do_POST = reply

        def log_message(self, *args):
            """Silences the default access log on stderr; `log` records the requests."""

    return Handler


def serve(address, family, name):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(CERT, KEY)
    context.sni_callback = lambda sock, sni, ctx: log(f"{name} sni={sni}")

    class Server(ThreadingHTTPServer):
        address_family = family
        request_queue_size = 128  # the default of 5 resets connections when a test sends 40 requests at once

        def handle_error(self, request, client_address):
            log(f"{name} connection error: {sys.exc_info()[1]}")

    server = Server((address, PORT), handler(name))
    server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)
    threading.Thread(target=server.serve_forever, daemon=True).start()


serve("127.0.0.1", socket.AF_INET, "A")
serve("::1", socket.AF_INET6, "B")
log("ready")
threading.Event().wait()
