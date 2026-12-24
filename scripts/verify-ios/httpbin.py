"""Plain HTTP stand-in for example.com and httpbin.org: only the routes `CYLCurlTests` calls. Run by unit.sh."""
import base64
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
HITS = {}  # requests per path+query, read by /hits
COUNTER = [0]  # requests answered by /cache-count


class Answer:
    """What a route answers: status, header fields, body, raw header lines, and seconds to wait before the headers / the body."""

    def __init__(self):
        self.status, self.headers, self.body, self.raw = 200, [], b"", []
        self.pause = 0.0  # between the header block and the body
        self.wait = 0.0  # before the header block


EARLY_REDIRECT = "/early-redirect"
TEXT_PLAIN = "text/plain; charset=utf-8"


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

    # One small method per route keeps `reply` simple. A route changes the `Answer` it is given.
    def route_root(self, answer, query, received):
        answer.body = b"<title>Example Domain</title>"

    def route_redirect_to(self, answer, query, received):  # to this server only: the request chooses the path, not the host
        target = urllib.parse.urlsplit(query["url"][0]).path
        answer.status, answer.headers = 302, [("Location", f"http://localhost:{PORT}{urllib.parse.quote(target)}")]

    def route_cookie_count(self, answer, query, received):  # how many Cookie header lines arrived
        answer.body = json.dumps({"count": len(self.headers.get_all("Cookie") or [])}).encode()

    def route_method(self, answer, query, received):
        answer.body = json.dumps({"method": self.command}).encode()

    def route_redirect_code(self, answer, query, received):  # ?code=303&to=/method: that status, to this server
        answer.status = int(query["code"][0])
        port = PORT + int(query.get("port", ["0"])[0])  # `port=1`: the second listening port
        answer.headers = [("Location", f"http://localhost:{port}{urllib.parse.quote(query['to'][0])}")]

    def route_late_redirect(self, answer, query, received):  # ?code=&to=&delay=ms: the body follows the headers late
        self.route_redirect_code(answer, query, received)
        answer.body, answer.pause = b"redirect body", int(query["delay"][0]) / 1000
        answer.wait = int(query.get("wait", ["0"])[0]) / 1000

    def route_location(self, answer, query, received):  # ?code=302&to=<any URL>: that Location, verbatim
        answer.status, answer.headers = int(query["code"][0]), [("Location", query["to"][0])]
        answer.body = b"location body"

    def route_vary_cookie(self, answer, query, received):  # cacheable, but the answer depends on the cookie
        COUNTER[0] += 1
        answer.headers, answer.body = [("Cache-Control", "public, max-age=600"), ("Vary", "Cookie")], str(COUNTER[0]).encode()

    def route_vary_star(self, answer, query, received):  # cacheable, but `*` stands among the names of Vary
        COUNTER[0] += 1
        answer.headers, answer.body = [("Cache-Control", "public, max-age=600"), ("Vary", "Accept-Encoding, *")], str(COUNTER[0]).encode()

    def route_stale_etag(self, answer, query, received):  # stale after 1 s, with an ETag (the entry may be answered offline)
        COUNTER[0] += 1
        answer.headers, answer.body = [("Cache-Control", "max-age=1"), ("ETag", '"s1"')], str(COUNTER[0]).encode()

    def route_ranged(self, answer, query, received):  # abcdef, or the part the Range header asks for (206), cacheable
        data, requested = b"abcdef", self.headers.get("Range")
        answer.headers = [("Cache-Control", "public, max-age=60"), ("ETag", '"v1"')]
        if requested:
            first, last = (int(number) for number in requested.split("=")[1].split("-"))
            answer.status, answer.body = 206, data[first:last + 1]
            answer.headers.append(("Content-Range", f"bytes {first}-{last}/{len(data)}"))
        else:
            answer.body = data

    def route_reval_lower(self, answer, query, received):  # stale at once with an ETag; the 304 names its headers in lower case
        if self.headers.get("If-None-Match") == '"v1"':
            answer.status = 304
            answer.raw += [b"cache-control: max-age=600\r\n", b"etag: \"v1\"\r\n"]
        else:
            answer.headers, answer.body = [("Cache-Control", "max-age=0"), ("ETag", '"v1"')], b"body"

    def route_basic_auth(self, answer, query, received):  # ?login=user:password: 401 unless that Basic login came
        sent = self.headers.get("Authorization", "")
        if sent != "Basic " + base64.b64encode(query["login"][0].encode()).decode():
            answer.status, answer.headers = 401, [("WWW-Authenticate", 'Basic realm="cyl"')]
        answer.body = sent.encode()

    def route_cut_gzip(self, answer, query, received):  # a gzip answer without its last 8 bytes: all data, no end
        answer.headers, answer.body = [("Content-Encoding", "gzip")], gzip.compress(b"the whole body")[:-8]

    def route_count(self, answer, query, received):  # the length of the request body
        answer.body = str(len(received)).encode()

    def route_range_gzip(self, answer, query, received):  # a server that compresses, then cuts the range out of that
        data = bytes(range(256)) * 8
        if "gzip" in self.headers.get("Accept-Encoding", ""):
            data = gzip.compress(data)
            answer.headers = [("Content-Encoding", "gzip")]
        first, last = (int(number) for number in self.headers["Range"].split("=")[1].split("-"))
        answer.status, answer.body = 206, data[first:last + 1]
        answer.headers.append(("Content-Range", f"bytes {first}-{last}/{len(data)}"))

    def route_aged(self, answer, query, received):  # arrives older than its max-age; a 304 says it is new again
        answer.headers = [("Cache-Control", "max-age=600"), ("ETag", '"a1"')]
        if self.headers.get("If-None-Match"):
            answer.status = 304
            answer.headers.append(("Age", "0"))
        else:
            answer.headers.append(("Age", "600"))
            answer.body = b"aged body"

    def route_move_after(self, answer, query, received):  # first a cacheable answer, then 302 to /only-304
        answer.headers = [("Cache-Control", "no-cache"), ("ETag", '"m1"')]
        if HITS[self.path] == 1:
            answer.body = b"old body"
        else:
            answer.status, answer.headers = 302, [("Location", f"/only-304?id={query['id'][0]}")]

    def route_only_304(self, answer, query, received):  # 304 to any validator, the resource otherwise
        if self.headers.get("If-None-Match"):
            answer.status = 304
        else:
            answer.body = b"target body"

    def route_language(self, answer, query, received):  # one variant per Accept-Language, 304 to the right validator
        french = self.headers.get("Accept-Language") == "fr"
        answer.headers = [("Cache-Control", "no-cache"), ("ETag", '"fr"' if french else '"en"'), ("Vary", "Accept-Language")]
        if self.headers.get("If-None-Match") == ('"fr"' if french else '"en"'):
            answer.status = 304
        else:
            answer.body = b"bonjour" if french else b"hello"

    def route_hits(self, answer, query, received):  # ?of=/path?query: how many requests it got
        answer.body = str(HITS.get(query["of"][0], 0)).encode()

    def route_host_cookie(self, answer, query, received):  # sets a cookie and says which Host and Cookie arrived
        answer.headers = [("Set-Cookie", "cylhost=new; Path=/")]
        answer.body = json.dumps({"host": self.headers.get("Host"), "cookie": self.headers.get("Cookie", "")}).encode()

    def route_loop(self, answer, query, received):  # redirects to itself, for ever
        answer.status, answer.headers = 302, [("Location", "/loop")]

    def route_early_redirect(self, answer, query, received):  # answers 307 to /<method> before it read the request body
        answer.status, answer.headers = 307, [("Location", f"http://localhost:{PORT}{query.get('to', ['/' + self.command.lower()])[0]}")]

    def route_hop_cookie(self, answer, query, received):  # 302 that sets a cookie, then on to `to` (same host)
        answer.status, answer.headers = 302, [("Set-Cookie", "cylhop=new; Path=/"), ("Location", query["to"][0])]

    def route_empty_location(self, answer, query, received):  # a 3xx whose Location has no value
        answer.status, answer.headers, answer.body = int(query["code"][0]), [("Location", "")], b"empty location body"

    def route_cache_count(self, answer, query, received):  # cacheable; the body counts how often the server was asked
        COUNTER[0] += 1
        seconds = int(self.path_only[len("/cache-count/"):])
        answer.headers, answer.body = [("Cache-Control", f"public, max-age={seconds}")], str(COUNTER[0]).encode()

    def route_raw_headers(self, answer, query, received):  # a header line without a space after the colon, and one in Latin-1
        answer.raw.append(b"X-No-Space:tight\r\n")
        answer.headers = [("X-Latin1", "caf\u00e9")]

    def route_not_modified(self, answer, query, received):  # a 3xx without Location
        answer.status = 304

    def route_status(self, answer, query, received):  # any status, no Location
        answer.status = int(self.path_only[len("/status/"):])

    def route_gzip(self, answer, query, received):
        answer.headers, answer.body = [("Content-Encoding", "gzip")], gzip.compress(b'{"gzipped": true}')

    def route_cookies_set(self, answer, query, received):
        name, value = (urllib.parse.quote(part) for part in self.path_only.split("/")[3:5])
        answer.status = 302
        answer.headers = [("Set-Cookie", f"{name}={value}; Path=/"), ("Location", "/cookies")]

    def route_cookies(self, answer, query, received):
        pairs = (item.strip().partition("=") for item in self.headers.get("Cookie", "").split(";") if item)
        answer.body = json.dumps({"cookies": {html.escape(name): html.escape(value) for name, _, value in pairs}}).encode()

    def route_cache(self, answer, query, received):
        seconds = self.path_only[len("/cache/"):]
        answer.headers = [("Cache-Control", f"public, max-age={int(seconds)}")] if seconds else []

    def route_delay(self, answer, query, received):
        time.sleep(min(int(self.path_only[len("/delay/"):]), 10))

    def route_echo(self, answer, query, received):  # /headers, /post, /put, /patch, /delete
        echoed = {html.escape(name): html.escape(value) for name, value in self.headers.items()}
        answer.body = json.dumps({"headers": echoed, "data": html.escape(received.decode("utf-8", "replace"))}).encode()

    EXACT = {"/": route_root, "/redirect-to": route_redirect_to, "/cookie-count": route_cookie_count,
             "/method": route_method, "/redirect-code": route_redirect_code, "/late-redirect": route_late_redirect,
             "/hop-cookie": route_hop_cookie, "/location": route_location, EARLY_REDIRECT: route_early_redirect, "/basic-auth": route_basic_auth, "/cut-gzip": route_cut_gzip, "/loop": route_loop, "/host-cookie": route_host_cookie, "/vary-cookie": route_vary_cookie, "/vary-star": route_vary_star, "/stale-etag": route_stale_etag, "/ranged": route_ranged, "/reval-lower": route_reval_lower, "/hits": route_hits, "/range-gzip": route_range_gzip, "/aged": route_aged, "/move-after": route_move_after, "/only-304": route_only_304, "/language": route_language, "/count": route_count,
             "/empty-location": route_empty_location, "/raw-headers": route_raw_headers,
             "/not-modified": route_not_modified, "/gzip": route_gzip, "/cookies": route_cookies,
             "/headers": route_echo, "/post": route_echo, "/put": route_echo, "/patch": route_echo, "/delete": route_echo}
    # Longer prefixes first: "/cache-count/" before "/cache".
    PREFIXES = [("/cache-count/", route_cache_count), ("/status/", route_status), ("/cookies/set/", route_cookies_set),
                ("/cache", route_cache), ("/delay/", route_delay)]

    def read_late(self):
        """Sends 200 and its headers first, waits, then reads the request body and answers with its size (12 digits)."""
        self.send_response(200)
        self.send_header("Content-Type", TEXT_PLAIN)
        self.send_header("Content-Length", "12")
        self.end_headers()
        self.wfile.flush()
        time.sleep(0.5)
        self.wfile.write(f"{len(self.body()):012d}".encode())

    def slow_sink(self):
        """Reads the request body slowly (256 KiB every 0.1 s, so 16 MiB take 6.4 s) and answers with its size (12 digits): bytes keep flowing for seconds."""
        self.connection.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 65536)  # the client cannot park the body in buffers
        remaining, total = int(self.headers.get("Content-Length") or 0), 0
        while remaining > 0:
            chunk = self.rfile.read(min(262144, remaining))
            if not chunk:
                break
            remaining -= len(chunk)
            total += len(chunk)
            time.sleep(0.1)
        body = f"{total:012d}".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def early_413(self):
        """Answers 413 and closes, before it reads the request body; the answer's body follows 0.3 s after its headers."""
        self.send_response(413)
        self.send_header("Content-Type", TEXT_PLAIN)
        self.send_header("Content-Length", "9")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.flush()
        time.sleep(0.3)
        self.wfile.write(b"too large")
        self.close_connection = True

    def drip_plain(self):
        """text/plain without nosniff, five bytes, one each second: the URL loading system holds them back to find the type."""
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", "5")
        self.end_headers()
        for byte in b"drips":
            time.sleep(1)
            self.wfile.write(bytes([byte]))
            self.wfile.flush()

    def reply(self):
        parts = urllib.parse.urlsplit(self.path)
        path, query = parts.path, urllib.parse.parse_qs(parts.query)
        self.path_only = path
        if path != "/hits":
            HITS[self.path] = HITS.get(self.path, 0) + 1
        if path == "/read-late":
            return self.read_late()
        if path == "/slow-sink":
            return self.slow_sink()
        if path == "/drip-plain":
            return self.drip_plain()
        if path == "/early-413":
            return self.early_413()
        received = b"" if path == EARLY_REDIRECT else self.body()  # that route answers before the body is read
        answer = Answer()
        handler = self.EXACT.get(path) or next((route for prefix, route in self.PREFIXES if path.startswith(prefix)), None)
        if handler:
            handler(self, answer, query, received)
        else:
            answer.status = 404
        if answer.wait:
            time.sleep(answer.wait)
        self.send_response(answer.status)
        self.send_header("Content-Type", TEXT_PLAIN)
        self.send_header("X-Content-Type-Options", "nosniff")
        for header, value in answer.headers:
            self.send_header(header, value)
        for line in answer.raw:
            self._headers_buffer.append(line)
        self.send_header("Content-Length", str(len(answer.body)))
        self.end_headers()
        if answer.pause:
            time.sleep(answer.pause)
        if self.command != "HEAD":
            self.wfile.write(answer.body)
        if path == EARLY_REDIRECT:  # now take the rest of the upload the client may still send
            try:
                self.body()
            except (ValueError, OSError):
                self.close_connection = True

    def do_CONNECT(self):
        """A proxy that answers every CONNECT with the status in the host name (`c302.x:443` -> 302), and sets a cookie."""
        status = int(self.path[1:4])
        self.send_response(status)
        self.send_header("Set-Cookie", "cylconnect=1; Path=/")
        self.send_header("Location", f"http://localhost:{PORT}/")
        self.send_header("Content-Length", "0")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True

    do_GET = do_HEAD = do_POST = do_PUT = do_PATCH = do_DELETE = do_QUERY = reply

    def log_message(self, *args):
        """Silences the default access log on stderr."""


class Server(ThreadingHTTPServer):
    """Loopback only: `localhost` is ::1 or 127.0.0.1."""

    request_queue_size = 128  # 40 connections at once

    def handle_error(self, request, client_address):
        """A test that times out or cancels closes the connection early; that is not an error here."""


class ServerV6(Server):
    address_family = socket.AF_INET6


# Plain HTTP on purpose, on loopback only: the proxy test needs it, and the tests trust no certificate here.
for server in (Server(("127.0.0.1", PORT), Handler), ServerV6(("::1", PORT), Handler)):
    threading.Thread(target=server.serve_forever, daemon=True).start()
# A second port, for a redirect to another port of the same host. No silent fallback: a taken port fails the start
# (OSError), so a test that needs it never runs against a missing server.
for server in (Server(("127.0.0.1", PORT + 1), Handler), ServerV6(("::1", PORT + 1), Handler)):
    threading.Thread(target=server.serve_forever, daemon=True).start()
threading.Event().wait()
