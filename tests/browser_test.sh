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
# A certificate nobody vouches for.
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=127.0.0.1 -keyout "$work/key.pem" \
    -out "$work/cert.pem" 2>/dev/null
cat "$work/key.pem" >>"$work/cert.pem"
python3 -I -u tests/server.py "$work/cert.pem" >"$work/log" 2>"$work/server-errors" &
server=$!
tries=0
until port=$(sed -n 1p "$work/log") && both=$(sed -n 2p "$work/log") && [ -n "$both" ]; do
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
go 127.0.0.1:$port/second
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
    same "address field" "$(line navigation 2 'address: ')" "$site/second"
    same "back" "$(line navigation 3 'url: ')" "$site/start"
    same "back buttons" "$(line navigation 3 'back: ')" "false forward: true"
    same "forward" "$(line navigation 4 'title: ')" second
    same "failed load" "$(line navigation 5 'title: ')" "This page did not load"
    same "failed address" "$(line navigation 5 'address: ')" "http://127.0.0.1:59998/dead"
    same "reload asks the server again" "$(grep -c '^GET /second$' "$work/log")" 2
}

# tabs NAME N: the Nth report's tabs on one line, the active one starred.
tabs() { awk -v n="$2" '/^loading:/ { r++ } r == n && sub(/^tab:/, "") { printf "%s%s", s, $0; s = "," }' "$work/$1.txt"; }

check_tabs() {
    drive tabs "key cmd+t
wait
report
go 127.0.0.1:$port/two
wait
key cmd+t
go 127.0.0.1:$port/three
wait
go 127.0.0.1:$port/four
wait
report
key cmd+1
wait
report
key cmd+9
wait
key cmd+w
wait
report
key cmd+shift+t
wait
report
key cmd+[
wait
report
key cmd+2
key cmd+w
wait
report
key cmd+shift+]
wait
report
key cmd+shift+[
wait
report"
    same "new tab" "$(tabs tabs 1)" " start,*New Tab"
    same "new tab's address" "$(line tabs 1 'address: ')" ""
    same "three tabs" "$(tabs tabs 2)" " start, two,*four"
    same "Cmd-1" "$(tabs tabs 3)" "*start, two, four"
    same "Cmd-1's address" "$(line tabs 3 'address: ')" "$site/start"
    same "Cmd-9, Cmd-W" "$(tabs tabs 4)" " start,*two"
    same "reopened" "$(tabs tabs 5)" " start, two,*four"
    same "reopened tab can go back" "$(tabs tabs 6)" " start, two,*three"
    same "closing a middle tab" "$(tabs tabs 7)" " start,*three"
    same "next tab wraps" "$(tabs tabs 8)" "*start, three"
    same "previous tab wraps" "$(tabs tabs 9)" " start,*three"
}

check_popups() {
    # A page may open a tab only in answer to the user, and the new tab knows its opener.
    drive popups "go 127.0.0.1:$port/popup
wait
report
js document.querySelector('#blank').click()
wait
report
key cmd+w
wait
report"
    same "unasked window" "$(tabs popups 1)" "*popup"
    same "target=_blank" "$(tabs popups 2)" " popup,*next"
    same "back to the opener" "$(tabs popups 3)" "*popup"
    # Closing the last tab closes the window, which ends Vein.
    drive last "key cmd+w
pause 300
report"
    [ ! -s "$work/last.txt" ] || fail "closing the last tab did not quit"
}

check_menus() {
    # Copy and paste themselves are not pressed: the clipboard belongs to whoever is using the Mac.
    drive menus "menus
perform selectAll:
pause 5
js getSelection().toString().includes('quick brown fox')
key cmd+l
perform selectAll:"
    for item in "Undo undo: 8+z" "Redo redo: 9+z" "Cut cut: 8+x" "Copy copy: 8+c" "Paste paste: 8+v" \
        "Select All selectAll: 8+a"; do
        grep -qF "menu: Edit > $item" "$work/menus.txt" || fail "no menu item: $item"
    done
    twice=$(sed -n 's/^menu: .* \([0-9a-f]*+.\)$/\1/p' "$work/menus.txt" | sort | uniq -d)
    same "shortcuts used twice" "$twice" ""
    same "Select All in the page" "$(line menus 1 'js: ')" 1
}

check_https() {
    # This is 127.0.0.1 under a name Vein does not treat as this Mac. The server has no HTTPS.
    other="http://[::ffff:7f00:1]:$port"
    drive https "go $other/plain
wait
report
js document.querySelector('a').click()
wait
report
go $other/plain-again
wait
report
key cmd+t
go $site/sends-to-http?$other/plain-third
wait
report
js location='vein:proceed'
pause 5
report"
    same "warning" "$(line https 1 'title: ')" "This site is not secure"
    same "after continuing" "$(line https 2 'title: ')" plain
    same "accepted for the site" "$(line https 3 'title: ')" plain-again
    same "accepted in every tab" "$(line https 4 'title: ')" plain-third
    # A name typed without a scheme gets the same offer.
    drive https-typed "go [::ffff:7f00:1]:$port/typed
wait
report"
    same "typed name" "$(line https-typed 1 'title: ')" "This site is not secure"
    # Without the user's word nothing is sent, whoever starts the navigation or claims the button.
    drive http-refused "go $site/sends-to-http?$other/refused
wait
report
go $site/start
wait
js location='vein:proceed'
pause 5
report
js location='$other/refused'
wait
report
key cmd+r
wait
report"
    same "redirect to http" "$(line http-refused 1 'title: ')" "This site is not secure"
    same "a site using the button's address" "$(line http-refused 2 'title: ')" start
    same "script to http" "$(line http-refused 3 'title: ')" "This site is not secure"
    same "reloading the warning" "$(line http-refused 4 'title: ')" "This site is not secure"
    if grep -q '^GET /refused' "$work/log"; then fail "http was used without asking"; fi
}

# rows NAME N: the Nth report's panel rows on one line, the selected one starred.
rows() { awk -v n="$2" '/^loading:/ { r++ } r == n && sub(/^row:/, "") { printf "%s%s", s, $0; s = "," }' "$work/$1.txt"; }

check_certificates() {
    other="[::ffff:7f00:1]:$both"
    # Typed as http: offered, but only after saying that the certificate failed.
    drive certificate "go http://$other/bank
wait
js document.body.innerText.includes('certificate') + ' ' + document.querySelector('.button').innerText
report
js document.querySelector('a').click()
wait
report"
    same "says the certificate failed" "$(line certificate 1 'title: ')" "This site's certificate failed"
    same "and on the button" "$(line certificate 1 'js: ')" "true Ignore the failed certificate and use plain HTTP"
    same "plain http after choosing it" "$(line certificate 2 'title: ')" bank
    # Typed by name, or as https: no way past it, and nothing goes out over HTTP.
    drive no-way-past "go $other/vault
wait
report
js document.querySelectorAll('a').length
go https://$other/vault
wait
report
key cmd+r
wait
report
go http://$other/vault
wait
report"
    for n in 1 2 3; do same "refused" "$(line no-way-past $n 'title: ')" "This connection is not secure"; done
    same "without a button" "$(line no-way-past 1 'js: ')" 0
    if grep -qE '^(TLS )?GET /vault' "$work/log"; then fail "a request was sent despite the certificate"; fi
    if grep -q '^TLS' "$work/log"; then fail "a request was sent over a refused certificate"; fi
}

check_login() {
    drive login "go $site/members
wait
report
login me wrong
key cmd+r
wait
report
login me hunter2
key cmd+r
wait
report
go $site/members-too
wait
report
key cmd+shift+n
wait
go $site/members-hidden
wait
report"
    same "nothing entered" "$(line login 1 'title: ')" "not allowed"
    same "wrong password" "$(line login 2 'title: ')" "not allowed"
    same "signed in" "$(line login 3 'title: ')" members
    same "still signed in" "$(line login 4 'title: ')" members-too
    same "not in a private window" "$(line login 5 'title: ')" "not allowed"
    # A frame from another server gets no prompt, so it cannot take the login waiting here. (WebKit
    # itself never asks for pictures.)
    drive login-frame "login me hunter2
go $site/embeds
wait
report"
    grep -q '^GET /members-frame' "$work/log" || fail "the frame did not load"
    if grep -q '^SIGNED IN /members-frame' "$work/log"; then fail "a frame from elsewhere asked for a password"; fi
    # A password in an address is used but kept nowhere.
    drive login-address "go http://me:hunter2@127.0.0.1:$port/members-address
wait
key cmd+d
report"
    same "address without the password" "$(line login-address 1 'address: ')" "$site/members-address"
    if grep -rq hunter2 "$work"/login*.txt "$work"/data-login*; then fail "a password was written down"; fi
    if security find-internet-password -s 127.0.0.1 -a me >/dev/null 2>&1; then fail "a password reached the keychain"; fi
}

check_history() {
    drive history "go $site/two
wait
go $site/start
wait
go http://127.0.0.1:59998/dead
wait
key cmd+y
report
type T W
report
press Return
wait
report
key cmd+y
press Down
press Up
press Down
report
press Escape
report"
    same "history, without the page that failed" "$(rows history 1)" "*start, two"
    same "search" "$(rows history 2)" "*two"
    same "opening a page from history" "$(line history 3 'url: ')" "$site/two"
    same "arrow keys" "$(rows history 4)" " two,*start"
    same "Escape closes" "$(rows history 5)" ""
    same "saved" "$(tail -1 "$work/data-history/history.tsv" | cut -f2,4)" "2	two"

    # Kept between runs, then cleared.
    status=0
    "$work/vein" --data-dir "$work/data-history" --url "$site/start" --script "wait
key cmd+y
report
pick 0
pick 2
wait
report" >"$work/history-again.txt" 2>&1 || status=$?
    same "remembered" "$(rows history-again 1)" "*start, two"
    same "a click opens the row under it, and nothing for a heading" "$(line history-again 2 'url: ')" "$site/two"
}

check_bookmarks() {
    drive bookmarks "key cmd+d
go $site/two
wait
click Add bookmark
key cmd+opt+b
report
press Escape
click Remove bookmark
key cmd+opt+b
report"
    same "bookmarks" "$(rows bookmarks 1)" "*start, two"
    same "one removed" "$(rows bookmarks 2)" "*start"
    same "saved" "$(cat "$work/data-bookmarks/bookmarks.tsv")" "$site/start	start"

    # The start page shows it with the site's icon, a picture it must be able to decode. A private one does not.
    drive bookmarks "pause 10
key cmd+t
pause 5
js document.querySelectorAll('nav a').length + ' ' + document.querySelector('nav span').textContent
js const c = document.createElement('canvas').getContext('2d') ; c.drawImage(document.querySelector('nav img'), 0, 0) ; c.getImageData(16, 16, 1, 1).data.join()
js document.querySelector('nav a').click() ; 1
pause 5
wait
report
key cmd+shift+n
pause 5
js document.querySelectorAll('nav').length"
    same "a favorite" "$(line bookmarks 1 'js: ')" "1 start"
    same "with the colors of its icon" "$(line bookmarks 2 'js: ')" "0,170,0,255"
    same "opens the page" "$(line bookmarks 1 'url: ')" "$site/start"
    same "no favorites in a private window" "$(line bookmarks 4 'js: ')" 0
}

check_private() {
    drive private "js document.cookie = 'seen=yes; path=/'
key cmd+shift+n
wait
report
where keeps no history
js matchMedia('(prefers-color-scheme: dark)').matches
go $site/secret
wait
js 'cookie:' + document.cookie
js document.cookie = 'hidden=yes; path=/'
key cmd+shift+b
wait
key cmd+y
report
press Escape
key cmd+w
pause 5
wait
report
js 'cookie:' + document.cookie
pause 5"
    same "a private window starts empty" "$(tabs private 1)" "*New Tab"
    same "it is dark" "$(line private 2 'js: ')" 1
    same "it says so" "$(line private 1 'where: ')" "994 9 62 22"
    same "normal history is still there to search" "$(rows private 2)" "*start"
    same "cookies do not come in" "$(line private 3 'js: ')" "cookie:"
    same "back in the first window" "$(tabs private 3)" "*start"
    same "cookies do not go out" "$(line private 5 'js: ')" "cookie:seen=yes"
    if grep -rq secret "$work/data-private/history.tsv" "$work/data-private/sites-off.txt" 2>/dev/null; then fail "a private page was saved"; fi
    [ ! -e "$work/data-private/sites-off.txt" ] || fail "a private window's blocking choice was saved"
}

check_find_and_zoom() {
    drive find "key cmd+f
find brown fox
pause 5
js getSelection().toString()
report
find purple fox
pause 5
report
key cmd+=
key cmd+=
report
key cmd+-
report
key cmd+0
report"
    same "found text is selected" "$(line find 1 'js: ')" "brown fox"
    same "found" "$(line find 1 'find: ')" ""
    same "not found" "$(line find 2 'find: ')" "Not found"
    same "zoom" "$(sed -n 's/^zoom: //p' "$work/find.txt" | tr '\n' ' ')" "1.0 1.0 1.25 1.1 1.0 "
}

check_downloads() {
    drive downloads "go $site/file
pause 15
report
go $site/file
pause 15
key cmd+shift+j
report
press Escape
click Show downloads"
    folder="$work/data-downloads/downloads"
    same "the page stays" "$(line downloads 1 'title: ')" start
    same "saved, inside the folder" "$(cat "$folder/_.._notes.txt")" "saved by the test"
    same "listed, newest first" "$(rows downloads 2)" "*_.._notes 2.txt, _.._notes.txt"
    same "files" "$(ls "$folder" | wc -l | tr -d ' ')" 2
    xattr "$folder/_.._notes.txt" | grep -q com.apple.quarantine || fail "a download is not quarantined"
}

check_palette() {
    drive palette "key cmd+d
go $site/two
wait
key cmd+t
go $site/three
wait
key cmd+k
type tw
report
press Return
wait
report
key cmd+k
type start
report
press Return
wait
report
key cmd+k
type new tab
press Return
wait
report
key cmd+k
type tab
report
press Escape
key cmd+k
type no such thing
report
type rldpg
report"
    # "tw": the tab, which hides the same page in history, and a web search at the end.
    same "finds a tab first" "$(rows palette 1 | sed 's/two, .*, /two, /')" "*two, tw"
    same "lists a page once" "$(rows palette 1 | grep -o two | wc -l | tr -d ' ')" 1
    same "goes to the tab" "$(tabs palette 2)" "*two, three"
    same "a bookmark hides its history row" "$(rows palette 3)" "*start, start"
    same "opens a bookmark" "$(tabs palette 4)" "*start, three"
    same "runs a command" "$(tabs palette 5)" " start, three,*New Tab"
    rows palette 6 | grep -q "Reopen Closed Tab" || fail "palette: no commands listed"
    same "nothing found" "$(rows palette 7)" "*no such thing"
    same "letters apart" "$(rows palette 8)" "*Reload Page, rldpg"
}

# middle NAME N: the height of the middle of the thing the Nth `where` found.
middle() { line "$1" "$2" 'where: ' | awk '{ print $2 + $4 / 2 }'; }

check_toolbar_menu() {
    drive menu "click Menu
items
choose New Tab
pause 3
report
choose History
report
choose Bookmarks
choose Settings…
set Where tabs are shown = On top
pause 2
js innerWidth
choose New Private Window
pause 5
report"
    same "the menu" "$(line menu 1 'items: ')" "New Tab, New Window, New Private Window, -, History, Bookmarks, Downloads, -, Settings…"
    same "New Tab" "$(tabs menu 1)" " start,*New Tab"
    same "History" "$(rows menu 2)" "*start"
    same "Settings" "$(line menu 1 'js: ')" 1200
    same "New Private Window" "$(tabs menu 3)" "*New Tab"
}

check_layout() {
    drive layout "where close
where Back
where This page comes
report
resize 1600 700
where This page comes
resize 520 400
where This page comes
key cmd+t
wait
report
go http://127.0.0.1:59998/dead
wait
report"
    same "a page from this Mac" "$(line layout 1 'sign: ')" "This page comes from this Mac"
    same "the address is centered, and 720 wide at most" "$(line layout 3 'where: ' | cut -d' ' -f1) $(line layout 4 'where: ' | cut -d' ' -f1)" "246 446"
    same "it keeps clear of the buttons" "$(line layout 5 'where: ' | cut -d' ' -f1)" 224
    same "no page, no promise" "$(line layout 2 'sign: ')" "Search or enter address"
    same "Vein's own page" "$(line layout 3 'sign: ')" "Vein made this page"
    same "the window's buttons line up with the toolbar's" "$(middle layout 1)" "$(middle layout 2)"
}

# again NAME STEPS: opens the data left by drive NAME, with no address, as when Vein is started by hand.
again() {
    status=0
    "$work/vein" --data-dir "$work/data-$1" --script "$2" >"$work/$1-again.txt" 2>&1 || status=$?
    [ "$status" -eq 0 ] || { fail "$1 again: exit $status"; cat "$work/$1-again.txt"; }
}

check_settings() {
    drive settings "key cmd+,
set The size pages = 125%
set Light or dark = Dark
set download folder
set The address of another = http://spy.test/?q=%s
set The search engine = Bing
set When unused tabs = Never
set The page a new window = $site/two
pause 3
report
js matchMedia('(prefers-color-scheme: dark)').matches
click Home
wait
report
set Show the licenses
wait
report"
    same "settings are saved" "$(tr '\n' ',' <"$work/data-settings/settings.txt")" \
        "tabs side,theme dark,zoom 125,search https://www.bing.com/search?q=%s,home $site/two,restore yes,downloads ,blocking yes,sleep 0,"
    same "zoom" "$(line settings 1 'zoom: ')" 1.25
    same "theme" "$(line settings 1 'js: ')" 1
    same "Home" "$(line settings 2 'title: ')" two
    same "licenses" "$(line settings 3 'title: ')" Licenses
    rm "$work/data-settings/tabs.tsv"
    again settings "wait
report"
    same "the homepage opens" "$(line settings-again 1 'title: ') $(line settings-again 1 'zoom: ')" "two 1.25"
}

check_clearing() {
    drive clearing "js document.cookie = 'seen=yes; path=/; max-age=9999'
key cmd+,
set Clear the cache
pause 5
js 'cookie:' + document.cookie
set Clear cookies
pause 10
js 'cookie:' + document.cookie
key cmd+y
report
press Escape
set Clear history
pause 2
key cmd+y
report"
    same "clearing the cache keeps you signed in" "$(line clearing 2 'js: ')" "cookie:seen=yes"
    same "cookies are gone" "$(line clearing 3 'js: ')" "cookie:"
    same "history is still there, and then gone" "$(rows clearing 1) $(rows clearing 2)" "*start "
    same "from the file too" "$(cat "$work/data-clearing/history.tsv")" ""
}

check_search() {
    drive search "key cmd+t
wait
report
key cmd+,
set The address of another = $site/find?a=%s&b=1
go two words
wait
report
key cmd+t
pause 5
js document.querySelector('input').placeholder
js document.querySelector('input').value = 'c&d e' ; 1
js document.querySelector('form').requestSubmit() ; 1
pause 5
wait
report
key cmd+t
pause 5
js document.querySelector('input').value = '127.0.0.1:$port/next' ; document.querySelector('form').requestSubmit() ; 1
pause 5
wait
report"
    same "the start page" "$(line search 1 'title: ')" "New Tab"
    same "search from the address bar" "$(line search 2 'url: ')" "$site/find?a=two%20words&b=1"
    same "the start page names the engine" "$(line search 1 'js: ')" "Search with 127.0.0.1 or enter an address"
    same "search from the start page" "$(line search 3 'url: ')" "$site/find?a=c%26d%20e&b=1"
    same "an address typed there" "$(line search 4 'title: ')" next
}

check_tab_menu() {
    drive tab_menu "go $site/two
wait
key cmd+t
go $site/three
wait
key cmd+t
go $site/four
wait
tabmenu 0
items
choose Duplicate
wait
report
key cmd+[
wait
report
tabmenu 3
choose Pin
tabmenu 2
choose Mute
pause 3
report
drag 0 2
drag 3 0
pause 2
report
tabmenu 0
choose Unpin
tabmenu 3
items
tabmenu 0
choose Close Others
pause 3
report
tabmenu 0
items"
    same "the menu" "$(line tab_menu 1 'items: ')" "Reload, Duplicate, -, Pin, Mute, Move to New Window, -, Close, Close Others"
    same "duplicated beside it" "$(tabs tab_menu 1)" " two,*two, three, four"
    same "with the pages behind it" "$(line tab_menu 2 'url: ')" "$site/start"
    same "pinned first, and muted" "$(tabs tab_menu 3)" " four (pinned), two,*start (muted), three"
    same "pinned tabs stay first when dragged" "$(tabs tab_menu 4)" " four (pinned),*three, two, start (muted)"
    same "the menu says what it undoes" "$(line tab_menu 2 'items: ')" "Reload, Duplicate, -, Pin, Unmute, Move to New Window, -, Close, Close Others"
    same "the others closed" "$(tabs tab_menu 5)" "*four"
    same "one tab alone" "$(line tab_menu 3 'items: ')" "Reload, Duplicate, -, Pin, Mute, (Move to New Window), -, Close, (Close Others)"
}

check_page_menu() {
    drive page_menu "go $site/menus
wait
rightclick 20 30
pause 5
items
choose Open Link in New Tab
pause 10
choose Save Linked File
rightclick 20 150
pause 5
items
choose Save Image
choose Open Image in New Tab
pause 10
report
rightclick 700 350
pause 5
items
key cmd+,
set The address of another = $site/find?a=%s
js getSelection().selectAllChildren(document.querySelector('#words')); 1
rightclick 20 330
pause 5
choose Search with 127.0.0.1
wait
report
key cmd+1
pause 3
rightclick 20 30
pause 5
choose Open Link in New Private Window
wait
where keeps no history
pause 5"
    same "on a link" "$(line page_menu 1 'items: ' | cut -d- -f1)" \
        "Open Link in New Tab, Open Link in New Window, Open Link in New Private Window, Save Linked File, "
    same "on a picture" "$(line page_menu 2 'items: ' | cut -d- -f1)" "Open Image in New Tab, Save Image, Copy Image Address, "
    same "on the page" "$(line page_menu 3 'items: ' | sed 's/.*-, //')" "Add or Remove Bookmark, Show or Hide Reader, Find in Page…"
    same "opened behind" "$(tabs page_menu 1 | cut -d, -f1,3)" "*menus, next"
    same "words are searched for" "$(line page_menu 2 'url: ')" "$site/find?a=wordswords"
    same "a private window" "$(line page_menu 1 'where: ')" "994 9 62 22"
    same "saved" "$(ls "$work/data-page_menu/downloads" | tr '\n' ' ')" "icon.svg next.html "
}

check_stop() {
    drive stop "go $site/slow
pause 8
click Stop
pause 5
report
where Reload"
    same "stopped" "$(line stop 1 'loading: ')" false
    [ -n "$(line stop 1 'where: ')" ] || fail "the button does not offer to reload again"
}

check_icons() {
    # /named has an icon of its own and one on another site, which must not be asked.
    drive icons "pause 5
icons
key cmd+t
pause 5
icons
go $site/named
wait
pause 10
icons
go http://127.0.0.1:59998/dead
wait
pause 5
icons
key cmd+shift+n
pause 5
go http://127.0.0.1:$both/two
wait
pause 10
icons
pause 15"
    same "the site's favicon" "$(line icons 1 'icons: ')" 00aa00
    same "none on an empty tab" "$(line icons 2 'icons: ')" "00aa00, -"
    same "the one the page names" "$(line icons 3 'icons: ')" "00aa00, aa0000"
    same "none left over on another port" "$(line icons 4 'icons: ')" "00aa00, -"
    same "in a private window" "$(line icons 5 'icons: ')" 00aa00
    if grep -q "/icon-elsewhere" "$work/log"; then fail "another site was asked for an icon"; fi
    # Kept for the lists and the start page, but not from the private window, and gone with the history.
    same "kept by server" "$(cut -f1 "$work/data-icons/icons.tsv")" "$site"
    if grep -rq ":$both" "$work/data-icons"; then fail "an icon from a private window was written down"; fi
    drive icons "key cmd+,
set Clear history
pause 2"
    same "forgotten with the history" "$(cat "$work/data-icons/icons.tsv")" ""
}

check_move_tab() {
    # The page must go on as it was, and a private one must stay private.
    drive move "go $site/form
wait
js window.kept = 'still here'; document.querySelector('#note').value = 'typed'; 1
key cmd+t
go $site/two
wait
tabmenu 0
choose Move to New Window
pause 5
report
js window.kept + ' ' + document.querySelector('#note').value + ' ' + innerWidth
key cmd+shift+n
pause 3
go $site/secret-one
wait
js document.cookie = 'mine=yes; path=/'
key cmd+t
go $site/secret-two
wait
tabmenu 0
choose Move to New Window
pause 5
report
js document.cookie
where keeps no history
key cmd+w
pause 5
js document.cookie
pause 15"
    same "moved" "$(tabs move 1)" "*form"
    same "undisturbed" "$(line move 2 'js: ')" "still here typed 980"
    same "a private tab moves to a private window" "$(tabs move 2) $(line move 1 'where: ')" "*secret-one 994 9 62 22"
    same "with its cookies" "$(line move 4 'js: ')" "mine=yes"
    if grep -q secret "$work/data-move/history.tsv" "$work/data-move/tabs.tsv"; then fail "a private tab was written down"; fi
}

check_links_from_apps() {
    drive links "key cmd+shift+n
pause 5
open $site/two
wait
report
open file:///etc/passwd
open javascript:alert(1)
key cmd+t
pause 5
open $site/three
wait
report"
    same "a link opens in the window that is not private" "$(tabs links 1)" " start,*two"
    same "only web links, and an empty tab is used" "$(tabs links 2)" " start, two,*three"
}

check_restore() {
    drive restore "go $site/two
wait
key cmd+t
go $site/three
wait
tabmenu 1
choose Pin
key cmd+2
key cmd+shift+n
pause 3
go $site/secret
wait
pause 15"
    if grep -q secret "$work/data-restore/tabs.tsv"; then fail "a private tab was written down"; fi
    again restore "wait
report
key cmd+1
wait
report
key cmd+,
set Open the tabs
pause 3"
    same "the tabs are back, and only the one in front is loaded" "$(tabs restore-again 1)" "~three (pinned),*two"
    same "the other loads when chosen" "$(line restore-again 2 'title: ') $(tabs restore-again 2)" "three *three (pinned), two"
    same "nothing is kept when that is switched off" "$(cat "$work/data-restore/tabs.tsv")" ""
}

check_tabs_on_top() {
    drive top "key cmd+t
go $site/two
wait
js innerWidth + ' ' + innerHeight
key cmd+opt+s
pause 3
js innerWidth + ' ' + innerHeight
where New Tab
key cmd+t
pause 3
where New Tab
drag 2 0
pause 2
report
key cmd+,
key cmd+n
pause 5
where New Tab
set Where tabs are shown = At the side
pause 2
where New Tab
set Where tabs are shown = On top"
    set -- $(line top 1 'js: ') $(line top 2 'js: ')
    same "the page gets the side and gives up a strip" "$(($3 - $1)) $(($2 - $4))" "220 36"
    same "New Tab follows the last tab" "$(line top 1 'where: ' | cut -d' ' -f1,2) $(line top 2 'where: ' | cut -d' ' -f1,2)" "460 44 682 44"
    same "dragged sideways" "$(tabs top 1)" "*New Tab, start, two"
    same "a new window has them on top too" "$(line top 3 'where: ' | cut -d' ' -f1,2)" "238 44"
    same "the choice in Settings moves them back" "$(line top 4 'where: ' | cut -d' ' -f1,2)" "14 74"
    status=0
    "$work/vein" --data-dir "$work/data-top" --url "$site/start" --script "wait
where New Tab
key cmd+opt+s
pause 2
where New Tab" >"$work/top-again.txt" 2>&1 || status=$?
    same "remembered, and back at the side" "$(line top-again 1 'where: ' | cut -d' ' -f1,2) $(line top-again 2 'where: ' | cut -d' ' -f1,2)" "238 44 14 74"
}

check_sidebar() {
    drive sidebar "key cmd+t
go $site/two
wait
key cmd+t
go $site/three
wait
key cmd+ctrl+[
report
key cmd+ctrl+[
key cmd+ctrl+[
report
key cmd+ctrl+]
report
where New Tab
click New Tab
wait
where New Tab
report
js innerWidth
pause 5
key cmd+ctrl+s
js innerWidth
pause 5
key cmd+ctrl+s
drag 3 1
pause 2
report
click Close Tab
pause 2
report"
    same "moved up" "$(tabs sidebar 1)" " start,*three, two"
    same "stops at the top" "$(tabs sidebar 2)" "*three, start, two"
    same "moved down" "$(tabs sidebar 3)" " start,*three, two"
    same "the New Tab button" "$(tabs sidebar 4)" " start, three, two,*New Tab"
    same "it stays right below the last tab" "$(middle sidebar 1) $(middle sidebar 2)" "158 192"
    same "dragged" "$(tabs sidebar 5)" " start,*New Tab, three, two"
    same "closed with its button" "$(tabs sidebar 6)" " start,*three, two"
    same "the page takes the room" "$(( $(line sidebar 2 'js: ') - $(line sidebar 1 'js: ') ))" 220
}

check_sleep() {
    drive sleep "go $site/two
wait
key cmd+=
key cmd+t
go $site/form
wait
js document.querySelector('#note').value = 'not sent yet'
key cmd+t
go $site/popup
wait
js document.querySelector('#blank').click()
wait
key cmd+t
go $site/last
wait
pause 40
report
key cmd+k
type two
press Return
wait
report
key cmd+[
wait
report
key cmd+2
js 'note: ' + document.querySelector('#note').value
pause 5" --sleep-after 2
    # Only the first sleeps: the second holds text, and the popup and its opener may be talking.
    same "asleep" "$(tabs sleep 1)" "~two, form, popup, next,*last"
    same "awake again" "$(tabs sleep 2 | cut -c1-4)" "*two"
    same "still zoomed" "$(line sleep 2 'zoom: ')" 1.1
    same "with its history" "$(line sleep 3 'url: ')" "$site/start"
    same "typed text is still there" "$(line sleep 2 'js: ')$(line sleep 3 'js: ')" "note: not sent yet"
}

check_reader() {
    # A NUL in the text once ended Vein.
    drive reader "look dark
go $site/article
wait
js document.querySelectorAll('p').forEach(p => p.append('\\0')) || 'spoiled'
key cmd+shift+r
pause 10
wait
report
js document.querySelectorAll('nav, script').length + ' ' + document.querySelectorAll('main p').length + ' ' + document.querySelector('main p a').href
js document.body.innerText.includes('<b>') && getComputedStyle(document.body).backgroundColor
pause 5
key cmd+shift+r
wait
report
js document.querySelectorAll('nav').length
go $site/two
wait
key cmd+shift+r
pause 5
report
look light
js getComputedStyle(document.body).colorScheme + ' ' + matchMedia('(prefers-color-scheme: dark)').matches
pause 3"
    same "light mode reaches the page" "$(line reader 5 'js: ')" "normal false"
    same "keeps the address" "$(line reader 1 'url: ')" "$site/article"
    same "only the article" "$(line reader 2 'js: ')" "0 2 $site/next"
    same "in Vein's own style" "$(line reader 3 'js: ')" "rgb(15, 12, 13)"
    same "back to the page" "$(line reader 4 'js: ') $(line reader 2 'url: ')" "1 $site/article"
    same "no article" "$(line reader 3 'title: ')" two
}

check_viewers() {
    seen="getComputedStyle(document.querySelector('.view')).display + ' ' + getComputedStyle(document.querySelector('.raw')).display"
    drive viewer-csv "go $site/data/people.csv
wait
report
js [...document.querySelectorAll('th, td')].map(cell => cell.textContent).join('|')
js $seen
js document.querySelector('.switch').click()
js $seen
js document.querySelector('.raw').textContent.split('\\n')[1]
go $site/two
wait
key cmd+[
wait
report
key cmd+r
wait
js document.querySelectorAll('td').length
report
pause 3"
    same "keeps the address" "$(line viewer-csv 1 'url: ') $(line viewer-csv 1 'title: ')" "$site/data/people.csv people.csv"
    same "cells" "$(line viewer-csv 1 'js: ')" "name|town|Ada|London, UK|Alan|<b>Wilmslow</b>"
    same "table first" "$(line viewer-csv 2 'js: ')" "block none"
    same "then raw" "$(line viewer-csv 4 'js: ')" "none block"
    same "as it came" "$(line viewer-csv 5 'js: ')" 'Ada,"London, UK"'
    same "after going back" "$(line viewer-csv 2 'title: ')" people.csv
    same "after reloading" "$(line viewer-csv 6 'js: ')" 4

    drive viewer-md "go $site/data/README.md
wait
js document.querySelectorAll('svg, table, input:checked').length + ' ' + document.querySelector('h2').id
js document.querySelectorAll('.view a')[0].click()
pause 5
js location.hash + ' ' + (scrollY > 0 || document.documentElement.scrollHeight <= innerHeight)
js document.querySelectorAll('.view a')[1].click()
wait
report"
    same "Markdown" "$(line viewer-md 1 'js: ')" "3 the-end"
    same "links inside the file" "$(line viewer-md 3 'js: ')" "#the-end true"
    same "links out of it" "$(line viewer-md 1 'title: ')" next

    drive viewer-rest "go $site/data/config.yaml
wait
js document.querySelectorAll('details').length + ' ' + document.querySelector('.tree b').textContent
go $site/data/flow.mmd
wait
js document.querySelectorAll('svg').length
go $site/data/broken.yml
wait
js document.querySelector('header span').textContent.startsWith('Line ') + ' ' + document.querySelector('.view').textContent.includes('a: [1')
go $site/data/page.md
wait
report
go $site/data/notes.txt
pause 12
js document.querySelectorAll('header').length + ' ' + document.contentType
pause 5"
    same "YAML" "$(line viewer-rest 1 'js: ')" "1 8080"
    same "Mermaid" "$(line viewer-rest 2 'js: ')" 1
    same "a broken file" "$(line viewer-rest 3 'js: ')" "true true"
    same "HTML stays a page" "$(line viewer-rest 1 'title: ')" "a web page"
    same "other text stays text" "$(line viewer-rest 4 'js: ')" "0 text/plain"
}

check_save() {
    drive save "go $site/article
wait
key cmd+shift+s
pause 5
go $site/two
wait
key cmd+shift+s
pause 5
key cmd+shift+j
report"
    file="$work/data-save/downloads/On veins!.md"
    same "title and address" "$(sed -n '1p;3p' "$file" | tr '\n' ' ')" "# On veins\\! <$site/article> "
    grep -qF "[More](<$site/next>)" "$file" || fail "save: the link is missing"
    grep -qF '\<b\>' "$file" || fail "save: text was not kept literal"
    if grep -q "Menu words" "$file"; then fail "save: the menu was saved too"; fi
    grep -q "The quick brown fox" "$work/data-save/downloads/two.md" || fail "save: a page without an article"
    same "listed with downloads" "$(rows save 1)" "*two.md, On veins!.md"
}

check_paper() {
    drive paper "go $site/framed
wait
key cmd+p
pause 5
print-to $work/page.pdf
key cmd+p
until $work/page.pdf
print-to $work/frame.pdf
js frames[0].document.querySelector('button').click()
until $work/frame.pdf
go $site/article
wait
key cmd+s
pause 10
key cmd+k
type save page as pdf
press Return
pause 10
menus
key cmd+shift+j
report"
    folder="$work/data-paper/downloads"
    same "listed with downloads" "$(rows paper 1)" "*On veins!.pdf, On veins!.webarchive"
    same "the archive's address" "$(plutil -extract WebMainResource.WebResourceURL raw "$folder/On veins!.webarchive")" "$site/article"
    for file in "$folder/On veins!.pdf" "$folder/On veins!.webarchive"; do
        xattr "$file" | grep -q com.apple.quarantine || fail "$file is not marked as downloaded"
    done
    words() { osascript -l JavaScript -e 'ObjC.import("PDFKit"); function run(a) { return $.PDFDocument.alloc.initWithURL($.NSURL.fileURLWithPath(a[0])).string.js }' "$1" | tr '\r\n' '  '; }
    case "$(words "$folder/On veins!.pdf")" in *"Blood flows back to the heart"*) ;; *) fail "the PDF has no text" ;; esac
    case "$(words "$work/page.pdf")" in *framed*) ;; *) fail "the page was not printed" ;; esac
    # A page that prints only its frame, such as an invoice.
    case "$(words "$work/frame.pdf")" in *framed*) fail "more than the frame was printed" ;; *"Total due"*) ;; *) fail "the frame was not printed" ;; esac
    same "one way into full screen" "$(grep -c 'Enter Full Screen' "$work/paper.txt")" 1
}

check_access() {
    where="navigator.geolocation.getCurrentPosition(at => document.title = 'at ' + at.coords.latitude + ' ' + at.coords.longitude, no => document.title = 'no ' + no.code)"
    # What the tests answer is used once, so an unexpected question is refused.
    clang -dynamiclib -fobjc-arc -framework AppKit tests/visible.m -o "$work/visible.dylib"
    export DYLD_INSERT_LIBRARIES="$work/visible.dylib"
    drive location "place 52 13
js $where
pause 5
report
access 1
js $where
pause 5
report
key cmd+r
wait
access 1
js $where
pause 5
report
key cmd+r
wait
js $where
pause 5
report"
    unset DYLD_INSERT_LIBRARIES
    drive access "ask 1 http://elsewhere.test
pause 2
access 1
ask 3 https://elsewhere.test
pause 2
access 3
ask 3 $site
pause 2
ask 1 $site
pause 2
ask 2 $site
pause 2
access 2
ask 2 https://refused.test
pause 2
key cmd+r
wait
access 1
ask 2 https://refused.test
pause 2
key cmd+shift+n
go $site/two
wait
access 0
ask 1 $site
pause 2
access 3
ask 4 $site
pause 2
key cmd+w
pause 5"
    same "refused" "$(line location 1 'title: ')" "no 1"
    same "not asked again on the same page" "$(line location 2 'title: ')" "no 1"
    same "allowed after a reload" "$(line location 3 'title: ')" "at 52 13"
    same "not remembered" "$(line location 4 'title: ')" "no 1"
    same "the camera and microphone" "$(sed -nE 's/^js: (granted|refused)$/\1/p' "$work/access.txt" | tr '\n' ' ')" \
        "refused granted granted granted granted refused refused refused granted "
    same "what was kept" "$(sort "$work/data-access/permissions.tsv" | tr '\t\n' ' ,')" \
        "allow camera $site,allow microphone $site,deny microphone https://refused.test in $site,"
    drive access "ask 3 $site
pause 2
key cmd+,
set Make sites ask again
ask 1 $site
pause 2"
    same "until it is forgotten" "$(grep -c '^js: granted' "$work/access.txt") $(grep -c '^js: refused' "$work/access.txt")" "1 1"
    same "nothing left" "$(wc -c <"$work/data-access/permissions.tsv" | tr -d ' ')" 0
}

check_changes() {
    drive changes "go $site/news
wait
key cmd+shift+d
key cmd+k
type watch page
press Return
pause 5
key cmd+shift+d
key cmd+r
wait
key cmd+shift+d
wait
js [...document.querySelectorAll('ins, del')].map(line => line.tagName + ' ' + line.textContent).join(', ')
js document.body.textContent.includes('<b>The end') + ''
report
key cmd+shift+n
wait
go $site/news
wait
key cmd+shift+d
pause 5
key cmd+w
pause 5"
    same "what changed" "$(line changes 1 'js: ')" "DEL Edition 1, INS Edition 2"
    same "around it, as text" "$(line changes 2 'js: ')" true
    same "at the same address" "$(line changes 1 'url: ')" "$site/news"
    same "what it said" "$(grep '^vein: ' "$work/changes.txt" | tr '\n' ',')" "vein: This page is not watched,vein: Watching this page,vein: Nothing has changed yet,vein: a watched page has changed,vein: Private windows are not watched,"
    if grep -rq "Edition 3" "$work/data-changes"; then fail "a private window's page was kept"; fi
    [ "$(cat "$work"/data-changes/watched/*.new | grep -c 'Edition 2')" = 1 ] || fail "the last version was not kept"
    # Later, the choice is remembered; then the page is let go.
    drive changes "go $site/news
wait
key cmd+k
type watch page
press Return
pause 3"
    same "remembered, then let go" "$(grep '^vein: ' "$work/changes.txt" | tr '\n' ',')" "vein: a watched page has changed,vein: No longer watching this page,"
    [ -z "$(ls "$work/data-changes/watched")" ] || fail "a page let go left something behind"
}

all="reader navigation tabs popups menus https certificates login history bookmarks private find_and_zoom downloads palette toolbar_menu layout settings clearing search tab_menu page_menu stop icons move_tab links_from_apps restore tabs_on_top sidebar sleep viewers save paper access changes"
running="" count=0
finish() {
    for started in $running; do wait "$started" || fail "a group stopped early"; done
    running=""
}
for group in ${*:-$all}; do
    "check_$group" &
    running="$running $!"
    count=$((count + 1))
    # So many at once that they do not wait for each other, and leave the Mac usable.
    if [ $((count % 12)) = 0 ]; then finish; fi
done
finish

if [ -s "$work/failures" ]; then echo "$(wc -l <"$work/failures") failure(s)"; exit 1; fi
echo "PASS: browser"
