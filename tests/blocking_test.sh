#!/bin/sh
# End-to-end proof of what the rules stop. A local server logs what arrives; the built browser
# loads the test page against it. Needs a logged-in macOS session.
set -eu
cd "$(dirname "$0")/.."
BLOOD="${BLOOD:-$HOME/.blood/bin/blood}"
KINDS="img script iframe stylesheet fetch beacon websocket"
work=$(mktemp -d)
server=""
trap '[ -z "$server" ] || { kill "$server"; wait "$server"; } 2>/dev/null || true; rm -rf "$work"' EXIT

# Runs overlap, so failures are collected in a file.
: >"$work/failures"
fail() { echo "FAIL: $*" | tee -a "$work/failures"; }

# VEIN names a binary that is already built.
if [ -n "${VEIN:-}" ]; then cp "$VEIN" "$work/vein"; else "$BLOOD" build vein.main -o "$work/vein" >/dev/null; fi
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

printf '||localhost^$third-party\n@@||localhost^*/excepted/\n' >"$work/block.filters"
printf '||localhost^$script,third-party,domain=127.0.0.1\n||localhost^$image,domain=other.test\n' >"$work/typed.filters"
printf '||localhost^$~script,third-party\n' >"$work/not-script.filters"
printf '||localhost^\n' >"$work/everything.filters"
printf '||localhost^$document\n' >"$work/document.filters"
printf '/blocked/*\n' >"$work/path.filters"
page="http://127.0.0.1:$port/index.html"

# visit RUN DATA_DIR EXPECTED_STATUS [vein options]
visit() {
    run=$1 data=$2 want=$3
    shift 3
    status=0
    "$work/vein" --smoke --data-dir "$work/$data" --url "$page?run=$run" "$@" >"$work/$run.txt" 2>&1 || status=$?
    [ "$status" -eq "$want" ] || { fail "$run: exit $status, not $want"; cat "$work/$run.txt"; }
}
# arrived PATH RUN: did the request reach the server?
arrived() { grep -qE "\"(GET|POST) /$1\?run=$2 " "$work/log"; }
expect() { arrived "$1" "$2" || fail "$2: $1 did not arrive"; }
refuse() { if arrived "$1" "$2"; then fail "$2: $1 reached the server"; fi; }
# every EXPECT_OR_REFUSE GROUP RUN
every() { for kind in $KINDS; do "$1" "$2/$kind" "$3"; done; }

# Every group below has its own data directory and run names, so groups run side by side.

check_lists() {
    # The committed rules are what the converter makes from the committed lists.
    mkdir "$work/lists"
    cp filterlists/easylist.txt filterlists/easyprivacy.txt "$work/lists/"
    "$BLOOD" run vein.tools.main -- "$work/lists" >/dev/null
    cmp -s "$work/lists/rules.json.gz" filterlists/rules.json.gz || fail "filterlists/rules.json.gz is out of date"
    cmp -s "$work/lists/REPORT.txt" filterlists/REPORT.txt || fail "filterlists/REPORT.txt is out of date"
}

check_control() {
    # With blocking off for the page's site, everything arrives, so the test can see it.
    visit control control 0 --site-off 127.0.0.1 --filters "$work/block.filters"
    every expect allowed control
    every expect blocked control
    every expect excepted control
    expect x-300x600.png control
    expect __activity.gif control
}

check_bundled() {
    # The bundled lists alone.
    visit bundled bundled 0
    every expect allowed bundled
    every expect blocked bundled
    refuse x-300x600.png bundled
    refuse __activity.gif bundled
    expect x300x600.png bundled

    # They are compiled once and reused.
    before=$(stamp bundled)
    sleep 1
    visit cached bundled 0
    [ "$before" = "$(stamp bundled)" ] || fail "cached: the bundled list was compiled again"
}

check_custom() {
    # Extra filters: blocks, and an exception that overrides them.
    visit custom custom 0 --filters "$work/block.filters"
    every expect allowed custom
    every refuse blocked custom
    every expect excepted custom
}

check_types() {
    # Resource type and domain=: only scripts, only from pages on 127.0.0.1.
    visit typed typed 0 --filters "$work/typed.filters"
    refuse blocked/script typed
    expect blocked/img typed
    expect blocked/fetch typed

    visit negated typed 0 --filters "$work/not-script.filters"
    expect blocked/script negated
    for kind in img iframe stylesheet fetch beacon websocket; do refuse "blocked/$kind" negated; done
}

check_top_level() {
    # A plain filter never blocks the page itself; a $document filter does.
    status=0
    "$work/vein" --smoke --data-dir "$work/top" --filters "$work/everything.filters" \
        --url "http://localhost:$port/index.html?run=top" >"$work/top.txt" 2>&1 || status=$?
    [ "$status" -eq 0 ] || fail "top: exit $status"
    expect index.html top
    refuse allowed/img top
    "$work/vein" --smoke --data-dir "$work/top" --filters "$work/document.filters" \
        --url "http://localhost:$port/index.html?run=doc" >"$work/doc.txt" 2>&1 || true
    refuse index.html doc
}

# The off switch: off with its button, remembered, then on again with its shortcut.
arrivals_by_load() { # RUN LOAD PATH
    awk -v page="/index.html?run=$1 " -v want="/$3?run=$1 " -v load="$2" \
        'index($0, page) { n++ } n == load && index($0, want) { found = 1 } END { exit !found }' "$work/log"
}
switch_steps='wait
click turn
wait
report'
check_switch() {
    visit switch-off switch 0 --filters "$work/block.filters" --script "$switch_steps"
    grep -q 'blocking is now off for 127.0.0.1' "$work/switch-off.txt" || fail "switch-off: the button did nothing"
    if arrivals_by_load switch-off 1 blocked/img; then fail "switch-off: blocked before the switch"; fi
    arrivals_by_load switch-off 2 blocked/img || fail "switch-off: still blocked after the switch"
    [ "$(cat "$work/switch/sites-off.txt")" = "127.0.0.1" ] || fail "switch-off: not saved"
    visit remembered switch 0 --filters "$work/block.filters"
    every expect blocked remembered
    expect x-300x600.png remembered
    visit switch-on switch 0 --filters "$work/block.filters" --script "wait
key cmd+shift+b
wait
report"
    arrivals_by_load switch-on 1 blocked/img || fail "switch-on: blocked while still off"
    if arrivals_by_load switch-on 2 blocked/img; then fail "switch-on: not blocked after the switch"; fi
    [ -z "$(cat "$work/switch/sites-off.txt")" ] || fail "switch-on: not saved"
    [ "$(stored switch)" -le 2 ] || fail "old compiled lists are piling up"
}

# In Settings: an exception taken back, and then blocking switched off for good.
check_settings() {
    visit settings settings 0 --filters "$work/block.filters" --site-off 127.0.0.1 --script "wait
key cmd+,
set Turn blocking back on
key cmd+r
wait
set Block ads
key cmd+r
wait
key cmd+shift+b
report"
    arrivals_by_load settings 1 blocked/img || fail "settings: the exception was ignored"
    if arrivals_by_load settings 2 blocked/img; then fail "settings: not blocked after the exception was removed"; fi
    arrivals_by_load settings 3 blocked/img || fail "settings: still blocked after blocking was switched off"
    grep -q '^blocking no$' "$work/settings/settings.txt" || fail "settings: not saved"
    visit settings-off settings 0 --filters "$work/block.filters"
    expect blocked/img settings-off
}

# Switched off in a private window: it works there, and only there, and nothing on disk says so, even
# after another site is switched off in a normal window.
check_private_switch() {
    "$work/vein" --data-dir "$work/hush" --filters "$work/path.filters" --url "http://localhost:$port/start" --script "wait
key cmd+shift+n
wait
go http://127.0.0.1:$port/index.html?run=hush
wait
key cmd+shift+b
wait
report
go http://localhost:$port/index.html?run=still
wait
key cmd+w
pause 5
go http://127.0.0.1:$port/index.html?run=after
wait
go http://localhost:$port/index.html?run=normal
wait
key cmd+shift+b
wait
report" >"$work/hush.txt" 2>&1 || fail "private switch: exit $?"
    if arrivals_by_load hush 1 blocked/img; then fail "private switch: blocked nothing before the switch"; fi
    arrivals_by_load hush 2 blocked/img || fail "private switch: still blocked after the switch"
    refuse blocked/img still
    refuse blocked/img after
    [ "$(cat "$work/hush/sites-off.txt")" = "localhost" ] || fail "private switch: the site was saved"
    [ ! -e "$work/hush/private-rules" ] || fail "private switch: its rules were left on disk"
}

stored() { ls "$work/$1/rules" | grep -c '^ContentRuleList-bundled-'; }
stamp() { stat -f '%m %z' "$work/$1/rules/"ContentRuleList-bundled-* | sort; }

check_broken() {
    # Rules that do not compile: say so, exit 2, and request nothing at all.
    visit broken broken 2 --bad-rules
    grep -q 'ad blocking could not start' "$work/broken.txt" || fail "bad rules: no message"
    refuse index.html broken
}

groups=""
for group in lists control bundled custom types top_level switch settings private_switch broken; do
    "check_$group" &
    groups="$groups $!"
done
for group in $groups; do wait "$group" || fail "a group stopped early"; done

if [ -s "$work/failures" ]; then echo "$(wc -l <"$work/failures") failure(s)"; exit 1; fi
echo "PASS: blocking"
