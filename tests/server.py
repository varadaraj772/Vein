#!/usr/bin/env python3
"""The local site browser_test.sh visits. Prints its port, a second port, then one line per request.

The second port speaks HTTP and HTTPS, with the certificate and key in the file named on the command
line. Requests that reach it over HTTPS are printed with a leading "TLS".
"""
import base64, http.server, socket, ssl, sys, threading, time, urllib.parse

LOGIN = "Basic " + base64.b64encode(b"me:hunter2").decode()


# Name: type and text.
FILES = {
    "people.csv": ("text/csv", 'name,town\nAda,"London, UK"\nAlan,<b>Wilmslow</b>\n'),
    "README.md": ("text/plain", "# Set up\n\nSee [the end](#the-end) and [next](/next).\n\n|a|b|\n|-|-|\n|1|2|\n\n```mermaid\n"
                  "flowchart LR\n  A[Start] --> B{Ready?}\n  B -->|yes| C[Go]\n```\n\n## The end\n\n- [x] done\n"),
    "config.yaml": ("text/yaml", "service: web\nport: 8080\nhosts:\n  - a.test\n  - b.test\n"),
    "flow.mmd": ("text/plain", "flowchart TD\n  A[Client] --> B[(Cache)]\n  B --> C{Hit?}\n  C -->|no| D[Server]\n"),
    "broken.yml": ("text/plain", "a: [1\nb: 2\n"),
    "page.md": ("text/html", "<title>a web page</title><p>served as HTML</p>"),
    "notes.txt": ("text/plain", "a,b\n1,2\n"),
}


news = 0


def log(line):
    # In one piece, since requests arrive at the same time and print() would mix their lines.
    sys.stdout.write(line + "\n")
    sys.stdout.flush()


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        secure = isinstance(self.connection, ssl.SSLSocket)
        log(("TLS " if secure else "") + f"{self.command} {self.path}")
        if self.path.startswith("/members"):
            if self.headers.get("Authorization") != LOGIN:
                self.send_response(401)
                self.send_header("WWW-Authenticate", 'Basic realm="Your bank"')
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                return self.wfile.write(b"<title>not allowed</title>")
            log(f"SIGNED IN {self.path}")
        if self.path.startswith("/sends-to-http?"):
            self.send_response(302)
            self.send_header("Location", urllib.parse.unquote(self.path.split("?", 1)[1]))
            return self.end_headers()
        if self.path.startswith("/file"):
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Disposition", 'attachment; filename="../../notes.txt"')
            self.end_headers()
            return self.wfile.write(b"saved by the test")
        if self.path.startswith("/data/"):
            kind, text = FILES[self.path.removeprefix("/data/")]
            self.send_response(200)
            self.send_header("Content-Type", kind + "; charset=utf-8")
            self.end_headers()
            return self.wfile.write(text.encode())
        if self.path.startswith("/icon") or self.path == "/favicon.ico":
            self.send_response(200)
            self.send_header("Content-Type", "image/svg+xml")
            self.end_headers()
            return self.wfile.write(('<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><rect width="100" height="100" fill="#%s"/></svg>'
                                     % ("a00" if "named" in self.path else "0a0")).encode())
        name = self.path.split("?")[0].strip("/") or "index"
        body = f"<!DOCTYPE html><title>{name}</title><h1>{name}</h1>"
        body += '<p id="words">The quick brown fox.</p><a id="next" href="/next">next</a>'
        if name == "article":
            text = "Blood flows back to the heart through veins, slowly and at low pressure. " * 3
            body = ("<!DOCTYPE html><title>On veins</title><nav><p>" + "Menu words that are long enough to count. " * 9
                    + f"</p></nav><article><h1>On veins</h1><p>{text}<a href='/next'>More</a></p>"
                    + f"<script>document.title += '!'</script><p>{text}&lt;b&gt;</p></article>")
        if name == "embeds":
            body += f'<iframe src="http://localhost:{server.server_port}/members-frame"></iframe>'
        if name == "news":
            global news
            news += 1
            body = f"<title>news</title><p>Always here</p><p>Edition {news}</p><p>&lt;b&gt;The end</p>"
        if name == "named":
            body = (f'<link rel="icon" sizes="32x32" href="http://localhost:{server.server_port}/icon-elsewhere">'
                    '<link rel="shortcut icon" href="/icon-named">' + body)
        if name == "invoice":
            body = "<title>invoice</title><p>Total due</p><button onclick='print()'>Print</button>"
        if name == "framed":
            body += '<iframe src="/invoice"></iframe>'
        if name == "slow":
            body += '<img src="/never">'
        if name == "never":
            time.sleep(8)
        if name == "menus":
            body = ("<title>menus</title><body style='margin:0;font-size:60px'><div style='height:100px'><a href='/next'>LINKLINK</a></div>"
                    "<div style='height:100px'><img src='/icon.svg'></div><div style='height:100px'><a href='/two'><img src='/icon.svg?linked'></a></div>"
                    "<div style='height:100px' id='words'>wordswords</div>"
                    "<script>document.querySelector('a').dispatchEvent(new MouseEvent('contextmenu', { bubbles: true }))</script>")
        if name == "form":
            body += '<textarea id="note"></textarea>'
        if name == "popup":
            body += '<a id="blank" href="/next" target="_blank">new tab</a><script>open("/unasked")</script>'
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write(body.encode())

    def log_message(self, *args):
        pass


class BothHandler(Handler):
    def setup(self):
        # A TLS connection starts with byte 0x16.
        if self.request.recv(1, socket.MSG_PEEK) == b"\x16":
            self.request = tls.wrap_socket(self.request, server_side=True)
        super().setup()


class BothServer(http.server.ThreadingHTTPServer):
    def handle_error(self, request, address):
        pass  # A refused certificate ends the connection.


tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(sys.argv[1])
both = BothServer(("127.0.0.1", 0), BothHandler)
threading.Thread(target=both.serve_forever, daemon=True).start()
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
print(server.server_port, both.server_port, sep="\n", flush=True)
server.serve_forever()
