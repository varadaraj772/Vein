#!/usr/bin/env python3
"""Launch time and memory of a built Vein binary.

Launch time runs from starting the process until a local server receives the page request,
so it includes loading the block rules. Memory is the physical footprint 5 s later, for the
app and the WebKit processes that appeared with it.

    python3 -I tests/measure.py ./vein [launches] [-- extra vein options]
"""
import http.server, re, statistics, subprocess, sys, threading, time

seen = {}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        seen.setdefault(self.path, time.monotonic())
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(b"<!DOCTYPE html><title>measure</title><p>measure</p>")

    def log_message(self, *args):
        pass


def webkit_pids():
    out = subprocess.run(["pgrep", "-f", "com.apple.WebKit"], capture_output=True, text=True).stdout
    return {int(p) for p in out.split()}


def footprint_mb(pid):
    out = subprocess.run(["footprint", "-p", str(pid)], capture_output=True, text=True).stdout
    found = re.search(r"Footprint:\s+([\d.]+)\s+(KB|MB|GB)", out)
    if not found:
        return None
    return float(found[1]) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[found[2]]


def main():
    args = sys.argv[1:]
    extra = []
    if "--" in args:
        extra = args[args.index("--") + 1:]
        args = args[: args.index("--")]
    binary, launches = args[0], int(args[1]) if len(args) > 1 else 6
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()

    times, app_mb, total_mb = [], [], []
    for n in range(launches):
        path = f"/page-{n}"
        before = webkit_pids()
        start = time.monotonic()
        app = subprocess.Popen([binary, "--url", f"http://127.0.0.1:{server.server_port}{path}", *extra])
        try:
            while path not in seen:
                if app.poll() is not None or time.monotonic() - start > 90:
                    sys.exit(f"launch {n}: no page request")
                time.sleep(0.005)
            times.append((seen[path] - start) * 1000)
            time.sleep(5)
            own = footprint_mb(app.pid)
            helpers = [footprint_mb(p) for p in webkit_pids() - before]
            app_mb.append(own or 0)
            total_mb.append((own or 0) + sum(h or 0 for h in helpers))
        finally:
            app.terminate()
            app.wait()
        time.sleep(2)
        print(f"launch {n + 1}: {times[-1]:.0f} ms, app {app_mb[-1]:.0f} MB, with WebKit {total_mb[-1]:.0f} MB")

    later = times[1:] or times
    print(f"first launch {times[0]:.0f} ms; later launches median {statistics.median(later):.0f} ms")
    print(f"memory median: app {statistics.median(app_mb):.0f} MB, with WebKit {statistics.median(total_mb):.0f} MB")


if __name__ == "__main__":
    main()
