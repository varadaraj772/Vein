#!/usr/bin/env python3
"""Size, launch time and memory of a built Vein binary. No window appears.

Launch time runs from starting the process until a local server receives the page request, so it
includes loading the block rules. Memory is the physical footprint once the pages have settled, for
the app and for the WebKit processes working for it.

    python3 -I tests/measure.py ./vein [launches] [tabs] [asleep]

With `asleep`, every tab but the last is put to sleep before memory is read.
"""
import ctypes, http.server, os, re, statistics, subprocess, sys, tempfile, threading, time

SETTLE_SECONDS = 3
# Time for tabs to fall asleep and their processes to end.
SLEEP_SECONDS = 8
seen = {}
page = ("<!DOCTYPE html><title>measure</title>" + "<p>Some words to lay out and keep.</p>" * 2000).encode()
responsible = ctypes.CDLL(None).responsibility_get_pid_responsible_for_pid


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        seen.setdefault(self.path, time.monotonic())
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(page)

    def log_message(self, *args):
        pass


def webkit_processes():
    out = subprocess.run(["pgrep", "-lf", "com.apple.WebKit"], capture_output=True, text=True).stdout
    found = {}
    for line in out.splitlines():
        pid, _, command = line.partition(" ")
        found[int(pid)] = (re.search(r"com\.apple\.WebKit\.(\w+)", command) or ["", "?"])[1]
    return found


def footprint_mb(pid):
    out = subprocess.run(["footprint", "-p", str(pid)], capture_output=True, text=True).stdout
    found = re.search(r"Footprint:\s+([\d.]+)\s+(KB|MB|GB)", out)
    return float(found[1]) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[found[2]] if found else 0


def launch(binary, data, number, tabs, asleep):
    base = f"http://127.0.0.1:{server.server_port}/{number}"
    steps = ["wait"]
    for n in range(2, tabs + 1):
        steps += ["key cmd+t", f"go {base}-{n}", "wait"]
    steps.append("pause 3000")
    before = webkit_processes()
    start = time.monotonic()
    app = subprocess.Popen([binary, "--data-dir", data, "--url", f"{base}-1", "--script", "\n".join(steps),
                            *(["--sleep-after", "2"] if asleep else [])])
    try:
        while f"/{number}-{tabs}" not in seen:
            if app.poll() is not None or time.monotonic() - start > 90:
                sys.exit(f"launch {number}: no page request")
            time.sleep(0.002)
        took = (seen[f"/{number}-1"] - start) * 1000
        time.sleep(SLEEP_SECONDS if asleep else SETTLE_SECONDS)
        owner = responsible(app.pid)
        helpers = {p: k for p, k in webkit_processes().items() if p not in before and responsible(p) in (app.pid, owner)}
        sizes = {}
        for pid, kind in helpers.items():
            sizes.setdefault(kind, []).append(footprint_mb(pid))
        return took, footprint_mb(app.pid), sizes
    finally:
        app.terminate()
        app.wait()


def main():
    binary = sys.argv[1]
    launches = int(sys.argv[2]) if len(sys.argv) > 2 else 5
    tabs = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    asleep = "asleep" in sys.argv
    print(f"binary {os.path.getsize(binary) / 1e6:.2f} MB, {tabs} tab(s){', all but one asleep' if asleep else ''}")
    times, own, total = [], [], []
    with tempfile.TemporaryDirectory() as data:
        for number in range(launches):
            took, app, sizes = launch(binary, data, number, tabs, asleep)
            whole = app + sum(map(sum, sizes.values()))
            times.append(took), own.append(app), total.append(whole)
            detail = ", ".join(f"{k} {len(v)}x {sum(v):.0f}" for k, v in sorted(sizes.items()))
            print(f"launch {number + 1}: {took:.0f} ms; app {app:.0f} MB; {detail}; total {whole:.0f} MB", flush=True)
            time.sleep(1)
    later = slice(1, None) if launches > 1 else slice(None)
    print(f"first launch {times[0]:.0f} ms; later {statistics.median(times[later]):.0f} ms; "
          f"app {statistics.median(own[later]):.0f} MB; with WebKit {statistics.median(total[later]):.0f} MB")


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
main()
