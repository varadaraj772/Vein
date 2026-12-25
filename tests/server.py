#!/usr/bin/env python3
"""The local site browser_test.sh visits. Prints its port, then one line per request."""
import http.server, sys


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        print(self.command, self.path, flush=True)
        name = self.path.split("?")[0].strip("/") or "index"
        body = f"<!DOCTYPE html><title>{name}</title><h1>{name}</h1>"
        body += '<p id="words">The quick brown fox.</p><a id="next" href="/next">next</a>'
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
