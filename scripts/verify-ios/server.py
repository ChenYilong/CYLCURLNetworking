"""Local TLS server for run.sh: answers `A:<request body length>` on 127.0.0.1, `B:...` on ::1, and logs SNIs."""
import gzip
import hashlib
import select
import socket
import ssl
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT, CERT, KEY, LOG = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
BIND = sys.argv[5] if len(sys.argv) > 5 else "127.0.0.1"  # IPv4 address of server "A"; a LAN address for a device that cannot reach loopback


COOKIE_PAGE = "/get-cookie"
FIRST_ANSWERS = set()  # paths that answered `first` once; the reload checks ask for `/once` twice
# Path prefix: status, headers and body of the answers that do not depend on the request.
FIXED = {
    "/redirect": (302, [("Location", "/after-redirect-close")], b""),
    "/h2login": (302, [("set-cookie", "lower=1; Path=/"), ("location", COOKIE_PAGE)], b""),
    "/login": (302, [("Set-Cookie", "first=1; Expires=Wed, 09 Jun 2100 10:18:14 GMT; Path=/"),
                     ("Set-Cookie", "second=2; Path=/"), ("Location", COOKIE_PAGE)], b""),
    "/status503": (503, [], b"busy"),
    "/status404": (404, [], b"missing"),
    "/big": (200, [], b"x" * 1_000_000),
    "/gzip": (200, [("Content-Encoding", "gzip")], gzip.compress(b"hello gzip")),
    "/set-cookie": (200, [("Set-Cookie", "session=cyl; Path=/; Secure")], None),
    "/lower": (200, [("x-lower-case", "yes")], None),
}


def log(line):
    with open(LOG, "a") as f:
        f.write(line + "\n")


class Handler(BaseHTTPRequestHandler):
    name = ""  # "A" or "B", set for each server

    protocol_version = "HTTP/1.1"

    def reply(self):
        length = int(self.headers.get("Content-Length") or 0)
        received = self.rfile.read(length)
        log(f"{self.name} {self.command} {self.path} host={self.headers.get('Host')} ua={self.headers.get('User-Agent')}")
        if "resolve" in self.headers or "connectTo" in self.headers:
            log(f"{self.name} LEAK {self.path}")
        status, headers, body = self.answer(received)
        self.send_response(status)
        for header, value in headers:
            self.send_header(header, value)
        if "close" in self.path:
            self.send_header("Connection", "close")
            self.close_connection = True
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def answer(self, received):
        """Status, headers and body for this request. The request body is never sent back."""
        default = f"{self.name}:{len(received)}".encode()
        if self.path.startswith("/goto307?url="):  # 307: the method and body must survive
            return 307, [("Location", urllib.parse.unquote(self.path[len("/goto307?url="):]))], b""
        if self.path.startswith("/goto?url="):  # 302 to any URL, for redirects across ports or schemes
            return 302, [("Location", urllib.parse.unquote(self.path[len("/goto?url="):]))], b""
        for prefix, (status, headers, body) in FIXED.items():
            if self.path.startswith(prefix):
                return status, headers, default if body is None else body
        if self.path.startswith("/once"):  # `first` for the first request of this path, `again` for every later one
            seen = self.path in FIRST_ANSWERS
            FIRST_ANSWERS.add(self.path)
            return 200, [], (b"again" if seen else b"first")
        if self.path.startswith("/slow-watch"):  # like /slow, and the log says whether the client hung up meanwhile
            return 200, [], self.wait_for_hang_up()
        if self.path.startswith("/slow"):
            time.sleep(5)
        return 200, [], self.page(received) or default

    def wait_for_hang_up(self):
        """Waits up to 5 s for the client to close the connection; logs `slow-watch-gone` or `slow-watch-finished`."""
        deadline = time.time() + 5
        while time.time() < deadline:
            if select.select([self.connection], [], [], 0.1)[0]:
                try:
                    gone = self.connection.recv(1) == b""
                except OSError:
                    gone = True
                if gone:
                    log(f"{self.name} slow-watch-gone")
                    self.close_connection = True
                    return b"gone"
        log(f"{self.name} slow-watch-finished")
        return b"finished"

    def page(self, received):
        """Bodies that depend on the request; None for every other path."""
        if self.path.startswith("/method"):
            return self.command.encode()
        if self.path.startswith("/json"):
            return f'{{"server":"{self.name}","length":{len(received)}}}'.encode()
        if self.path.startswith("/digest"):
            return hashlib.sha256(received).hexdigest().encode()
        if self.path.startswith("/multipart"):
            found = b'name="field"' in received and b"value" in received
            return b"field found" if found else b"no field"
        if self.path.startswith(COOKIE_PAGE):
            return (self.headers.get("Cookie") or "none").encode()
        return None

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = reply

    def log_message(self, *args):
        """Silences the default access log on stderr; `log` records the requests."""


def serve(address, family, name):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(CERT, KEY)
    context.sni_callback = lambda sock, sni, ctx: log(f"{name} sni={sni}")

    class Server(ThreadingHTTPServer):
        address_family = family
        request_queue_size = 128  # the default of 5 resets connections when a test sends 40 requests at once

        def handle_error(self, request, client_address):
            log(f"{name} connection error: {sys.exc_info()[1]}")

    server = Server((address, PORT), type("Handler" + name, (Handler,), {"name": name}))
    server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)
    threading.Thread(target=server.serve_forever, daemon=True).start()


serve(BIND, socket.AF_INET, "A")
try:
    serve("::1", socket.AF_INET6, "B")
except OSError as error:  # a computer without IPv6 (a container): only the IPv6 checks need B
    log(f"B unavailable: {error}")
log("ready")
threading.Event().wait()
