#!/bin/sh
# End-to-end test of the browser itself: each group drives a hidden Vein through a script (see
# browser/script.blood) against a local server and checks what it reports. No window appears.
# Needs a logged-in macOS session. `tests/browser_test.sh GROUP...` runs only those groups.
set -eu
cd "$(dirname "$0")/.."
BLOOD="${BLOOD:-$HOME/.blood/bin/blood}"
work=$(mktemp -d)
server=""
trap '[ -z "$server" ] || { kill "$server"; wait "$server"; } 2>/dev/null || true; rm -rf "$work"' EXIT

: >"$work/failures"
fail() { echo "FAIL: $*" | tee -a "$work/failures"; }

# VEIN names a binary that is already built.
if [ -n "${VEIN:-}" ]; then cp "$VEIN" "$work/vein"; else "$BLOOD" build vein.main -o "$work/vein" >/dev/null; fi
python3 -I -u tests/server.py >"$work/log" 2>"$work/server-errors" &
server=$!
tries=0
until port=$(sed -n 1p "$work/log") && [ -n "$port" ]; do
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || { echo "server did not start"; exit 1; }
    sleep 0.1
done
site="http://127.0.0.1:$port"

# drive NAME STEPS [vein options]: runs the steps from /start; the output goes to NAME.txt.
drive() {
    name=$1 steps=$2
    shift 2
    status=0
    "$work/vein" --data-dir "$work/data-$name" --url "$site/start" --script "wait
$steps" "$@" >"$work/$name.txt" 2>&1 || status=$?
    [ "$status" -eq 0 ] || { fail "$name: exit $status"; cat "$work/$name.txt"; }
}
# line NAME N PREFIX: the rest of the Nth output line starting with PREFIX.
line() { grep "^$3" "$work/$1.txt" | sed -n "$2s/^$3//p"; }
# same WHAT GOT WANT
same() { [ "$2" = "$3" ] || fail "$1: got '$2', not '$3'"; }

check_navigation() {
    drive navigation "report
go 127.0.0.1:$port/two
wait
report
key cmd+[
wait
report
key cmd+]
wait
key cmd+r
wait
report
go http://127.0.0.1:59998/dead
wait
report"
    same "first title" "$(line navigation 1 'title: ')" start
    same "address field" "$(line navigation 2 'address: ')" "$site/two"
    same "back" "$(line navigation 3 'url: ')" "$site/start"
    same "back buttons" "$(line navigation 3 'back: ')" "false forward: true"
    same "forward" "$(line navigation 4 'title: ')" two
    same "failed load" "$(line navigation 5 'title: ')" "This page did not load"
    same "failed address" "$(line navigation 5 'address: ')" "http://127.0.0.1:59998/dead"
    same "reload asks the server again" "$(grep -c '^GET /two$' "$work/log")" 2
}

all="navigation"
running=""
for group in ${*:-$all}; do
    "check_$group" &
    running="$running $!"
done
for group in $running; do wait "$group" || fail "a group stopped early"; done

if [ -s "$work/failures" ]; then echo "$(wc -l <"$work/failures") failure(s)"; exit 1; fi
echo "PASS: browser"
