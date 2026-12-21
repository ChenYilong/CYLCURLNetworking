"""Plain HTTP stand-in for example.com and httpbin.org: only the routes `CYLCurlTests` calls. Run by unit.sh."""
import gzip
import json
import socket
import sys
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
        if path == "/":
            body = b"<title>Example Domain</title>"
        elif path == "/redirect-to":
            status, headers = int(query.get("status_code", ["302"])[0]), [("Location", query["url"][0])]
        elif path == "/gzip":
            headers, body = [("Content-Encoding", "gzip")], gzip.compress(b'{"gzipped": true}')
        elif path.startswith("/cookies/set/"):
            name, value = path.split("/")[3:5]
            status, headers = 302, [("Set-Cookie", f"{name}={value}; Path=/"), ("Location", "/cookies")]
        elif path == "/cookies":
            pairs = (item.strip().partition("=") for item in self.headers.get("Cookie", "").split(";") if item)
            body = json.dumps({"cookies": {name: value for name, _, value in pairs}}).encode()
        elif path.startswith("/cache"):
            seconds = path[len("/cache/"):]
            headers = [("Cache-Control", f"public, max-age={int(seconds)}")] if seconds else []
        elif path.startswith("/delay/"):
            time.sleep(min(int(path[len("/delay/"):]), 10))
        elif path in ("/headers", "/post", "/put", "/patch", "/delete"):
            body = json.dumps({"headers": dict(self.headers), "data": received.decode("utf-8", "replace")}).encode()
        else:
            status = 404
        self.send_response(status)
        for header, value in headers:
            self.send_header(header, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = reply

    def log_message(self, *args):
        """Silences the default access log on stderr."""


class Server(ThreadingHTTPServer):
    """Listens on IPv6 and IPv4, so `localhost` answers on either address."""

    address_family = socket.AF_INET6

    def server_bind(self):
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        super().server_bind()

    def handle_error(self, request, client_address):
        """A test that times out or cancels closes the connection early; that is not an error here."""


Server(("::", PORT), Handler).serve_forever()
