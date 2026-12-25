#!/usr/bin/env python3
"""The local site browser_test.sh visits. Prints its port, then one line per request."""
import http.server, urllib.parse


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        print(self.command, self.path, flush=True)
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
        name = self.path.split("?")[0].strip("/") or "index"
        body = f"<!DOCTYPE html><title>{name}</title><h1>{name}</h1>"
        body += '<p id="words">The quick brown fox.</p><a id="next" href="/next">next</a>'
        if name == "article":
            text = "Blood flows back to the heart through veins, slowly and at low pressure. " * 3
            body = ("<!DOCTYPE html><title>On veins</title><nav><p>" + "Menu words that are long enough to count. " * 9
                    + f"</p></nav><article><h1>On veins</h1><p>{text}<a href='/next'>More</a></p>"
                    + f"<script>document.title += '!'</script><p>{text}&lt;b&gt;</p></article>")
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


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
print(server.server_port, flush=True)
server.serve_forever()
