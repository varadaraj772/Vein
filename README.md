# Vein

A small web browser for macOS, written in [Blood](https://github.com/anomalyco/blood) on top of the
system `WKWebView`. It ships no browser engine of its own.

> **Status: early.** Vein is being turned into an everyday browser; see [the roadmap](PLAN.md).
> Blood itself is pre-alpha.

## What works

- An address field that takes addresses and searches (DuckDuckGo), back, forward, reload and a
  loading line. A page that fails to load says why.
- Tabs in a list beside the page, which hides and can be reordered: new, close, reopen with its history, Cmd-1 to Cmd-9. Links that
  ask for a new window open as tabs; pages cannot open one unasked.
- A command palette (Cmd-K) that finds open tabs, bookmarks, history and every command.
- Tabs out of sight for 30 minutes sleep to free memory, and load again when chosen. A tab that plays
  media, uses the camera or microphone, or holds text you typed stays awake.
- Reader mode (Cmd-Shift-R) shows an article without the page around it.
- History, bookmarks, several windows, and private windows that save nothing. Find in page and zoom.
- Downloads go to your Downloads folder, marked so macOS checks them. Vein never opens one.
- Ads and trackers are blocked before the first page loads, using
  [EasyList and EasyPrivacy](filterlists/README.md) by The EasyList authors.
- Blocking can be switched off for one site, and Vein remembers it.
- If the block rules cannot be loaded, Vein loads nothing and says why.
- Certificate checks are WebKit's defaults. Vein has no code that can override them.
- HTTPS first. An `http://` address is tried over HTTPS; if that fails, a warning comes before plain
  HTTP, once per site until you quit. Only this Mac (`localhost`) is exempt. The app bundle allows
  plain HTTP for web views only, in `Info.plist`.

## Requirements

- A Mac with Apple Silicon, macOS 15 or later. Developed and tested on macOS 26.7 only.
- Xcode or the Xcode Command Line Tools.
- Blood 0.0.22. Follow [Blood's install steps](https://github.com/anomalyco/blood#get-started), and
  read the install script before running it. Its `--version 0.0.22` option picks this release.
- Python 3, only for the end-to-end test.

## Build and run

From the repository root, with `blood` on your `PATH` (the installer puts it in `~/.blood/bin`):

```sh
blood run                          # open the browser
blood build vein.main -o vein      # or build a binary, then run ./vein
```

Quit with Cmd-Q or the window's close button. Every other shortcut is in the menus, which include the
usual Edit, View and Window commands.

### The app bundle

```sh
scripts/build-app.sh               # builds build/Vein.app
open build/Vein.app
```

The script renders the icon from [assets/icon/](assets/icon/), adds
[Info.plist](packaging/Info.plist) and the licenses, and signs the app ad hoc. An ad-hoc signature
is fine on the Mac that built it; other Macs will refuse it until the app is signed with a
Developer ID and notarized.

The first launch takes a couple of seconds while WebKit compiles the rules. Later launches reuse
the compiled list.

### Turning blocking off for a site

If a page is broken, click the shield beside the address or press **Cmd-Shift-B**. Blocking is switched off
for that site and its subdomains, and the page reloads. Press it again to switch blocking back on.
Each change recompiles the rules, which pauses Vein for a couple of seconds.

### Options

Pass them after `--`, as in `blood run vein.main -- --url https://www.wikipedia.org`.

| Option | Effect |
|---|---|
| `--url URL` | Open this page instead of the home page |
| `--filters FILE` | Also apply the Adblock filters in this file |
| `--site-off DOMAIN` | Switch blocking off for this site, this run only; repeatable |
| `--data-dir DIR` | Keep compiled rules and settings here instead of `~/Library/Application Support/Vein` |
| `--sleep-after SECONDS` | How long a tab must be out of sight before it sleeps (1800) |
| `--smoke` | Load the page without showing a window, print what happened and exit (status 1 if nothing loaded) |
| `--script STEPS` | For testing: run these steps without showing a window; see [script.blood](browser/script.blood) |
| `--bad-rules` | For testing: compile an invalid block list, to see the failure path (status 2) |

## Test

```sh
blood check
blood lint
blood test                  # unit tests
tests/blocking_test.sh      # end to end: what is blocked
tests/browser_test.sh       # end to end: everything else
```

The end-to-end tests need a logged-in macOS session, but no window appears. The blocking test serves
a page from a local server and reads the server's log to see which requests arrived. It checks that the committed rules match the lists, that requests arrive
when blocking is off and not when it is on, exceptions, `$` options, the off switch, caching and the
failure path. `tests/measure.py` reports size, launch time and memory for a built binary; see
[the results so far](docs/measurements.md).

## How blocking works

`convert.blood` turns Adblock filters into WebKit content rules. A filter that cannot be expressed
exactly is skipped; [the report](filterlists/REPORT.txt) counts them. The converted rules are built
into the binary, compiled by WebKit when they first run or change, and attached to the web view
before it exists. WebKit enforces them.

## Layout

| File | Contents |
|---|---|
| `main.blood` | Entry point and event loop |
| `options.blood` | Command-line options |
| `convert.blood`, `pattern.blood` | One Adblock filter to content rules |
| `rule_list.blood`, `rules.blood` | Whole lists to one ordered rule list |
| `vein_filters.blood` | Vein's own filters |
| `tools/convert.blood` | Regenerates the bundled rules |
| `filterlists/` | EasyList and EasyPrivacy, their license and the converted rules |
| `blocking.blood` | Loading the rules, and refusing to browse if that fails |
| `sites.blood` | Sites with blocking switched off |
| `browser/` | The browser: state and events, commands and menus, the window, Vein's own pages |
| `browser/script.blood` | Test scripts for a browser that is never shown |
| `cocoa.blood` | Objective-C and C bindings |
| `strings.blood` | String conversions |
| `shim/` | Small pieces of Objective-C; each file says why it is needed |
| `assets/icon/` | App icon; the small drawing is used at 64 px and below |
| `packaging/`, `scripts/build-app.sh` | The app bundle |
| `scripts/ffi-symbols.sh` | Lists the bindings in `package.blood` |
| `tests/` | End-to-end tests |

## License

Copyright 2026 Varadaraj Acharya. Licensed under the [Apache License, Version 2.0](LICENSE); see also
[NOTICE](NOTICE).

The bundled filter lists and the rules converted from them are **not** under Apache-2.0. They are
by The EasyList authors and used under [CC BY-SA 3.0](filterlists/LICENSE).
