"""Local TLS server for run.sh: answers `A:<request body length>` on 127.0.0.1, `B:...` on ::1, and logs SNIs."""
import socket
import ssl
import sys
import threading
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
            if self.path.startswith("/redirect"):
                self.send_response(302)
                self.send_header("Location", "/after-redirect-close")
                body = b""
            else:
                self.send_response(200)
                body = f"{name}:{len(received)}".encode()
            if "close" in self.path:
                self.send_header("Connection", "close")
                self.close_connection = True
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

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
