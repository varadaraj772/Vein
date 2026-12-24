#!/bin/sh
# End-to-end proof that the rules stop requests before they leave. A local server logs what
# arrives; the built browser loads the test page against it. Needs a logged-in macOS session.
set -eu
cd "$(dirname "$0")/.."
BLOOD="${BLOOD:-$HOME/.blood/bin/blood}"
KINDS="img script iframe stylesheet fetch beacon websocket"
work=$(mktemp -d)
server=""
trap '[ -z "$server" ] || { kill "$server"; wait "$server"; } 2>/dev/null || true; rm -rf "$work"' EXIT

"$BLOOD" build vein.main -o "$work/vein" >/dev/null
python3 -I -u -m http.server 0 --bind 127.0.0.1 --directory "$PWD/tests/site" \
    >"$work/out" 2>"$work/log" &
server=$!
port=""
tries=0
while [ -z "$port" ]; do
    port=$(sed -n 's/.* port \([0-9]*\) .*/\1/p' "$work/out")
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || { echo "server did not start"; exit 1; }
    sleep 0.1
done

failures=0
fail() { echo "FAIL: $*"; failures=$((failures + 1)); }
arrived() { grep -q "/$1/$2?run=$3 " "$work/log"; }

# visit RUN [extra vein options]
visit() {
    run=$1
    shift
    "$work/vein" --smoke --url "http://127.0.0.1:$port/index.html?run=$run" "$@" >"$work/$run.txt" 2>&1 ||
        fail "$run: vein exited $?"
    grep -q '^title: done' "$work/$run.txt" || fail "$run: the page did not finish"
    sed -n "s/^title: /$run page: /p" "$work/$run.txt"
}

# Control: without a rule for localhost, every request arrives. So the test can see them.
visit control
for kind in $KINDS; do
    arrived allowed "$kind" control || fail "control: allowed $kind did not arrive"
    arrived blocked "$kind" control || fail "control: localhost $kind did not arrive"
done

# With localhost on the block list: its requests never arrive, the others still do.
visit blocking --also-block localhost
for kind in $KINDS; do
    arrived allowed "$kind" blocking || fail "blocking: allowed $kind did not arrive"
    if arrived blocked "$kind" blocking; then fail "blocking: blocked $kind reached the server"; fi
done

# A rule list that does not compile: say so, exit 2, and request nothing at all.
status=0
"$work/vein" --smoke --bad-rules --url "http://127.0.0.1:$port/index.html?run=broken" \
    >"$work/broken.txt" 2>&1 || status=$?
[ "$status" -eq 2 ] || fail "bad rules: expected exit 2, got $status"
grep -q 'ad blocking could not start' "$work/broken.txt" || fail "bad rules: no message"
if grep -q 'run=broken' "$work/log"; then fail "bad rules: the page was requested anyway"; fi
sed -n 's/^vein: /bad rules message: /p' "$work/broken.txt"

echo "requests seen by the server:"
grep -o '"[A-Z][A-Z]* [^ ]*' "$work/log" | tr -d '"' | sort -k2 | sed 's/^/  /'
[ "$failures" -eq 0 ] && echo "PASS: blocking" || { echo "$failures failure(s)"; exit 1; }
