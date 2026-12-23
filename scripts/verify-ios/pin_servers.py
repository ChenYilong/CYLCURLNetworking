"""Keep-alive TLS servers for CYLCurlPinRedirectTests. Run by unit.sh. usage: pin_servers.py <dir A> <dir B> <proxy dir> <expired dir>
19449 is an https:// CONNECT proxy with the key in <proxy dir>; its tunnels go to 127.0.0.1.
Ports 19443 and 19447 use A's key; 19445 and 19446 use B's (another key, same root). 19444 has the expired certificate. /to/<host:port> redirects there."""
import select, socket, ssl, sys, threading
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

class Proxy(BaseHTTPRequestHandler):
    def do_CONNECT(self):
        upstream = socket.create_connection(("127.0.0.1", int(self.path.rsplit(":", 1)[1])))
        self.wfile.write(b"HTTP/1.1 200 Connection established\r\n\r\n")
        print("CONNECT", self.path, flush=True)
        # One thread does both directions: an SSLSocket must not be read and written from two threads at once.
        client = self.connection
        try:
            while True:
                ready = [client] if client.pending() else select.select([client, upstream], [], [], 30)[0]
                if not ready:
                    break
                for source in ready:
                    data = source.recv(65536)
                    if not data:
                        return
                    (upstream if source is client else client).sendall(data)
        except OSError:
            pass
        finally:
            upstream.close()
            self.close_connection = True

    def log_message(self, *args):
        pass  # no access log on stderr: do_CONNECT prints what it tunnels

servers = []  # every port is bound before the first thread starts: a taken one ends the process, so unit.sh notices
for port, folder in ((19443, sys.argv[1]), (19445, sys.argv[2]), (19446, sys.argv[2]), (19447, sys.argv[1]), (19444, sys.argv[4])):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(folder + "/leaf.pem", folder + "/leaf.key")
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)
    servers.append(server)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(sys.argv[3] + "/leaf.pem", sys.argv[3] + "/leaf.key")
proxy = ThreadingHTTPServer(("127.0.0.1", 19449), Proxy)
proxy.socket = context.wrap_socket(proxy.socket, server_side=True, do_handshake_on_connect=False)
servers.append(proxy)
for server in servers:
    threading.Thread(target=server.serve_forever).start()
