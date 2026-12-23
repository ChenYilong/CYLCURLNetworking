"""Servers that stall, on loopback, for run.sh: <port> accepts and never answers; <port + 1> is HTTP.

On the HTTP port `/conn` answers with the client's port (one per connection), `/host` with the Host header, `/stall` sends headers and 1 KB of a longer body and then
nothing, and every other request gets no answer. With a certificate and key as further arguments, <port + 2> is TLS:
the first connection answers its first request and is closed at its second; later ones handshake 1.5 s late.
"""
import socket
import ssl
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1])


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path in ("/host", "/conn"):
            body = (self.headers.get("Host") if self.path == "/host" else str(self.client_address[1])).encode()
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


def read_request(connection):
    data = b""
    while b"\r\n\r\n" not in data:
        chunk = connection.recv(4096)
        if not chunk:
            raise OSError("closed")
        data += chunk


def serve_dying(connection, number, context):
    try:
        connection.settimeout(30)
        if number:
            time.sleep(1.5)  # longer than the client's read timeout
        with context.wrap_socket(connection, server_side=True) as secure:
            read_request(secure)
            secure.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok")
            read_request(secure)  # a second request on it: close without an answer
    except OSError:
        connection.close()


def dying(listener, context):
    number = 0
    while True:
        connection, _ = listener.accept()
        threading.Thread(target=serve_dying, args=(connection, number, context), daemon=True).start()
        number += 1


if len(sys.argv) > 3:
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    tls.load_cert_chain(sys.argv[2], sys.argv[3])
    listener = socket.create_server(("127.0.0.1", PORT + 2))
    threading.Thread(target=dying, args=(listener, tls), daemon=True).start()

# Never accepted: the kernel completes the TCP handshake and nothing ever answers.
silent = socket.socket()
silent.bind(("127.0.0.1", PORT))
silent.listen(16)
server = ThreadingHTTPServer(("127.0.0.1", PORT + 1), Handler)
server.daemon_threads = True
threading.Thread(target=server.serve_forever, daemon=True).start()
threading.Event().wait()
