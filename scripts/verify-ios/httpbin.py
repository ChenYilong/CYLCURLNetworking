"""Plain HTTP stand-in for example.com and httpbin.org: only the routes `CYLCurlTests` calls. Run by unit.sh."""
import gzip
import html
import json
import socket
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8080


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def body(self):
        """The request body; libcurl sends PATCH and DELETE bodies chunked over HTTP/1.1."""
        if self.headers.get("Transfer-Encoding", "").lower() != "chunked":
            return self.rfile.read(int(self.headers.get("Content-Length") or 0))
        chunks = []
        while size := int(self.rfile.readline().split(b";")[0], 16):
            chunks.append(self.rfile.read(size))
            self.rfile.readline()
        self.rfile.readline()
        return b"".join(chunks)

    def reply(self):
        received = self.body()
        parts = urllib.parse.urlsplit(self.path)
        path, query = parts.path, urllib.parse.parse_qs(parts.query)
        status, headers, body = 200, [], b""
        raw = []  # header lines written as they are
        if path == "/":
            body = b"<title>Example Domain</title>"
        elif path == "/redirect-to":  # to this server only: the request chooses the path, not the host
            target = urllib.parse.urlsplit(query["url"][0]).path
            status, headers = 302, [("Location", f"http://localhost:{PORT}{urllib.parse.quote(target)}")]
        elif path == "/cookie-count":  # how many Cookie header lines arrived
            body = json.dumps({"count": len(self.headers.get_all("Cookie") or [])}).encode()
        elif path == "/method":
            body = json.dumps({"method": self.command}).encode()
        elif path == "/redirect-code":  # ?code=303&to=/method: that status, to this server (host `localhost`)
            status = int(query["code"][0])
            headers = [("Location", f"http://localhost:{PORT}{urllib.parse.quote(query['to'][0])}")]
        elif path == "/raw-headers":  # a header line without a space after the colon, and one in Latin-1
            raw.append(b"X-No-Space:tight\r\n")
            headers = [("X-Latin1", "caf\u00e9")]
        elif path == "/not-modified":  # a 3xx without Location
            status = 304
        elif path.startswith("/status/"):  # any status, no Location
            status = int(path[len("/status/"):])
        elif path == "/gzip":
            headers, body = [("Content-Encoding", "gzip")], gzip.compress(b'{"gzipped": true}')
        elif path.startswith("/cookies/set/"):
            name, value = (urllib.parse.quote(part) for part in path.split("/")[3:5])
            status, headers = 302, [("Set-Cookie", f"{name}={value}; Path=/"), ("Location", "/cookies")]
        elif path == "/cookies":
            pairs = (item.strip().partition("=") for item in self.headers.get("Cookie", "").split(";") if item)
            body = json.dumps({"cookies": {html.escape(name): html.escape(value) for name, _, value in pairs}}).encode()
        elif path.startswith("/cache"):
            seconds = path[len("/cache/"):]
            headers = [("Cache-Control", f"public, max-age={int(seconds)}")] if seconds else []
        elif path.startswith("/delay/"):
            time.sleep(min(int(path[len("/delay/"):]), 10))
        elif path in ("/headers", "/post", "/put", "/patch", "/delete"):
            echoed = {html.escape(name): html.escape(value) for name, value in self.headers.items()}
            body = json.dumps({"headers": echoed, "data": html.escape(received.decode("utf-8", "replace"))}).encode()
        else:
            status = 404
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("X-Content-Type-Options", "nosniff")
        for header, value in headers:
            self.send_header(header, value)
        for line in raw:
            self._headers_buffer.append(line)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = do_QUERY = reply

    def log_message(self, *args):
        """Silences the default access log on stderr."""


class Server(ThreadingHTTPServer):
    """Loopback only: `localhost` is ::1 or 127.0.0.1."""

    def handle_error(self, request, client_address):
        """A test that times out or cancels closes the connection early; that is not an error here."""


class ServerV6(Server):
    address_family = socket.AF_INET6


# Plain HTTP on purpose, on loopback only: the proxy test needs it, and the tests trust no certificate here.
for server in (Server(("127.0.0.1", PORT), Handler), ServerV6(("::1", PORT), Handler)):
    threading.Thread(target=server.serve_forever, daemon=True).start()
threading.Event().wait()
