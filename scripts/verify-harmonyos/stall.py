"""Servers that stall, on loopback, for run.sh: <port> accepts and never answers; <port + 1> is HTTP.

On the HTTP port `/conn` answers with the client's port (one per connection), `/host` with the Host header, `/encoding`
with the Accept-Encoding header, `/stall` sends headers and 1 KB of a longer body and then
nothing, and every other request gets no answer. With a certificate and key as further arguments, <port + 2> is TLS:
the first connection answers its first request and is closed at its second; later ones handshake 1.5 s late and
answer "replaced" if that second request had arrived. A path starting with `/probe` gets another answer:
`probe:retried:<body length>:<SHA-256 of the body>` when the same request head had been dropped before (so it is the
request sent again on a new connection), `probe:fresh:...` when not; a `/probe-late` request that is dropped is held for
65 s first (longer than the 60 s of a DNS entry), so the retry on a new connection comes late. A dropped `/probe…` request
is read to its end first, so the client has sent all of it when the connection closes; a dropped `/probe-cut…` request is
closed after its head, while the client is still sending the body (a reset in the middle of the send). <port + 3> and <port + 4> are HTTP/2 over TLS: each connection
answers its first request; to every further one <port + 3> and <port + 5> say nothing and <port + 4> resets the stream.
<port + 6> is HTTP/2 too and answers the first request with GOAWAY (INTERNAL_ERROR), a later connection with 200. On the HTTP port `/login`
redirects to `/auth` on the same origin, which answers with the Authorization header; `/login-away` redirects to it on
another origin (localhost), `/login-other` to it with the login x:y. `/gzip-cut` sends a gzip body without its trailer.
"""
import gzip
import hashlib
import socket
import ssl
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1])


idle_watched = threading.Event()
idle_closed = threading.Event()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path in ("/host", "/conn", "/encoding"):
            if self.path == "/conn":
                body = str(self.client_address[1]).encode()
            else:
                body = (self.headers.get("Host" if self.path == "/host" else "Accept-Encoding") or "").encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/idle-"):
            self.answer_idle_case()
            return
        if self.path.startswith("/login"):
            self.redirect_to_auth()
            return
        if self.path in ("/auth", "/gzip-cut"):
            self.answer_auth_or_cut_gzip()
            return
        if self.path == "/stall":
            self.send_response(200)
            self.send_header("Content-Length", "100000")
            self.end_headers()
            self.wfile.write(b"x" * 1024)
            self.wfile.flush()
        time.sleep(30)  # longer than every client waits
        self.close_connection = True

    def answer_idle_case(self):
        """The pool's idle limit. `/idle-slow` answers after `/idle-watched`, so the client gets its handle back last and
        takes it first; `/idle-closed` says whether the connection of `/idle-watched` has been closed."""
        if self.path == "/idle-slow":
            idle_watched.clear()
            idle_closed.clear()
            idle_watched.wait(10)
            time.sleep(0.5)
        body = b"ok"
        if self.path == "/idle-closed":
            body = b"closed" if idle_closed.wait(5) else b"open"
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        if self.path == "/idle-watched":
            self.watched = True
            idle_watched.set()

    def finish(self):
        if getattr(self, "watched", False):
            idle_closed.set()
        super().finish()

    def answer_auth_or_cut_gzip(self):
        """/auth sends the Authorization header back; /gzip-cut a gzip body without its trailer."""
        body = (self.headers.get("Authorization") or "").encode()
        self.send_response(200)
        if self.path == "/gzip-cut":
            body = gzip.compress(b"x" * 1000)[:-8]
            self.send_header("Content-Encoding", "gzip")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def redirect_to_auth(self):
        """An absolute redirect to /auth on this origin, on another one, or with a login of its own."""
        targets = {"/login": "http://127.0.0.1:%d/auth", "/login-away": "http://localhost:%d/auth",
                   "/login-other": "http://x:y@127.0.0.1:%d/auth", "/login-one": "http:/x:y@127.0.0.1:%d/auth",
                   "/login-three": "///x:y@127.0.0.1:%d/auth"}
        self.send_response(302)
        self.send_header("Location", targets[self.path] % (PORT + 1))
        self.send_header("Content-Length", "0")
        self.end_headers()

    do_GET = do_POST = reply

    def log_message(self, *args):
        """Silences the default access log on stderr."""


def read_request(connection):
    """The request head, and the bytes of the body that came with it."""
    data = b""
    while b"\r\n\r\n" not in data:
        chunk = connection.recv(4096)
        if not chunk:
            raise OSError("closed")
        data += chunk
    head, _, rest = data.partition(b"\r\n\r\n")
    return head, rest


def read_body(connection, head, rest):
    """The body announced by Content-Length; None for a chunked one, which is not read (the answer says so)."""
    lowered = head.lower()
    if b"transfer-encoding: chunked" in lowered:
        return None
    if b"content-length:" not in lowered:
        return b""
    size = int(lowered.split(b"content-length:")[1].split(b"\r\n")[0])
    # A bytearray grows in place. `bytes += chunk` copied all of it for every TLS record (16 KB): about 500 MB of copying
    # for one 4 MB upload, which took a second on a starved machine instead of milliseconds.
    body = bytearray(rest)
    began = time.monotonic()
    try:
        while len(body) < size:
            chunk = connection.recv(65536)
            if not chunk:
                raise OSError("closed")
            body += chunk
    finally:
        # Says where the time of a slow test went: with this line the request reached the server, without it it did not.
        if time.monotonic() - began > 5:
            print("stall.py: %s: %d of %d body bytes after %.1f s" % (path_of(head).decode("latin-1"), len(body), size,
                  time.monotonic() - began), file=sys.stderr, flush=True)
    return bytes(body[:size])


second_request = threading.Event()
cut_upload = threading.Event()  # the next connection is that upload, sent again: it needs no delay
dropped_heads = set()  # SHA-256 of the head of every request that was dropped at a connection's second request
LATE_SECONDS = 65


def probe_answer(head, body):
    """`probe:retried|fresh:<length>:<SHA-256>`: was a request with this head dropped before?"""
    retried = hashlib.sha256(head).digest() in dropped_heads
    digest = "chunked" if body is None else "%d:%s" % (len(body), hashlib.sha256(body).hexdigest())
    return ("probe:%s:%s" % ("retried" if retried else "fresh", digest)).encode()


def path_of(head):
    return head.split(b" ")[1]


def serve_dying(connection, number, context):
    try:
        connection.settimeout(30)
        if number and not cut_upload.is_set():
            time.sleep(1.5)  # longer than the client's read timeout
        cut_upload.clear()
        with context.wrap_socket(connection, server_side=True) as secure:
            head, rest = read_request(secure)
            if path_of(head).startswith(b"/probe"):
                body = probe_answer(head, read_body(secure, head, rest))
            else:
                body = b"replaced" if number and second_request.is_set() else b"ok"
            secure.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: %d\r\n\r\n%s" % (len(body), body))
            head, rest = read_request(secure)  # a second request on it: close without an answer
            dropped_heads.add(hashlib.sha256(head).digest())
            second_request.set()
            if path_of(head).startswith(b"/probe") and not path_of(head).startswith(b"/probe-cut"):
                read_body(secure, head, rest)  # the body is read first: the client has sent all of it when the connection closes
            if path_of(head).startswith(b"/probe-late"):
                time.sleep(LATE_SECONDS)
            if path_of(head).startswith(b"/probe-cut"):
                cut_upload.set()
    except OSError:
        connection.close()


def frame(kind, flags, stream, payload=b""):
    return len(payload).to_bytes(3, "big") + bytes((kind, flags)) + stream.to_bytes(4, "big") + payload


def read_exactly(stream, size):
    data = stream.read(size)
    if len(data) < size:
        raise OSError("closed")
    return data


def serve_http2(connection, reset, context):
    """Just enough of RFC 9113 to answer one request (`reset` is None: GOAWAY instead); headers are not decoded."""
    try:
        connection.settimeout(30)
        with context.wrap_socket(connection, server_side=True) as secure, secure.makefile("rb") as stream:
            read_exactly(stream, 24)  # the client's preface
            secure.sendall(frame(4, 0, 0))  # SETTINGS
            answered = False
            while True:
                head = read_exactly(stream, 9)
                payload = read_exactly(stream, int.from_bytes(head[:3], "big"))
                kind, flags, number = head[3], head[4], int.from_bytes(head[5:], "big")
                if kind == 4 and not flags & 1:
                    secure.sendall(frame(4, 1, 0))  # SETTINGS ACK
                elif kind == 6 and not flags & 1 and not answered:
                    secure.sendall(frame(6, 1, 0, payload))  # PING ACK, not from a connection gone silent
                elif kind == 1 and reset is None:
                    secure.sendall(frame(7, 0, 0, (0).to_bytes(4, "big") + (2).to_bytes(4, "big")))  # GOAWAY
                elif kind == 1 and not answered:
                    # HEADERS, 0x88 is ":status: 200"; DATA with END_STREAM.
                    secure.sendall(frame(1, 4, number, b"\x88") + frame(0, 1, number, b"ok"))
                    answered = True
                elif kind == 1 and reset:
                    secure.sendall(frame(3, 0, number, (2).to_bytes(4, "big")))  # RST_STREAM INTERNAL_ERROR
    except OSError:
        connection.close()


def serve_goaway_once(connection, number, context):
    """GOAWAY on the first connection; a later one is answered, so a request that is sent again would succeed."""
    serve_http2(connection, None if number == 0 else False, context)


def accept(listener, serve, *args):
    number = 0
    while True:
        connection, _ = listener.accept()
        arguments = (connection, number, *args) if serve in (serve_dying, serve_goaway_once) else (connection, *args)
        threading.Thread(target=serve, args=arguments, daemon=True).start()
        number += 1


def listen(port, serve, *args):
    listener = socket.create_server(("127.0.0.1", port))
    threading.Thread(target=accept, args=(listener, serve, *args), daemon=True).start()


if len(sys.argv) > 3:
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    tls.load_cert_chain(sys.argv[2], sys.argv[3])
    listen(PORT + 2, serve_dying, tls)
    h2 = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    h2.minimum_version = ssl.TLSVersion.TLSv1_2
    h2.load_cert_chain(sys.argv[2], sys.argv[3])
    h2.set_alpn_protocols(["h2"])
    listen(PORT + 3, serve_http2, False, h2)
    listen(PORT + 4, serve_http2, True, h2)
    listen(PORT + 5, serve_http2, False, h2)
    listen(PORT + 6, serve_goaway_once, h2)

# Never accepted: the kernel completes the TCP handshake and nothing ever answers.
silent = socket.socket()
silent.bind(("127.0.0.1", PORT))
silent.listen(16)
server = ThreadingHTTPServer(("127.0.0.1", PORT + 1), Handler)
server.daemon_threads = True
threading.Thread(target=server.serve_forever, daemon=True).start()
threading.Event().wait()
