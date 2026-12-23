"""Keep-alive TLS servers for CYLCurlPinRedirectTests. Run by unit.sh. usage: pin_servers.py <dir A> <dir B>
Ports 19443 and 19447 use A's key; 19445 and 19446 use B's (another key, same root). /to/<host:port> redirects there."""
import ssl, sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        target = self.path.startswith("/to/") and self.path[4:]
        body = b"" if target else b"hello"
        self.send_response(302 if target else 200)
        if target:
            self.send_header("Location", f"https://{target}/hello")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        print(self.server.server_port, self.headers.get("Host"), self.path, "client", self.client_address[1], flush=True)

servers = []  # every port is bound before the first thread starts: a taken one ends the process, so unit.sh notices
for port, folder in ((19443, sys.argv[1]), (19445, sys.argv[2]), (19446, sys.argv[2]), (19447, sys.argv[1])):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(folder + "/leaf.pem", folder + "/leaf.key")
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    servers.append(server)
for server in servers:
    threading.Thread(target=server.serve_forever).start()
