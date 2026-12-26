# Vein

A fast, lightweight web browser for developers on macOS, written in
[Blood](https://github.com/anomalyco/blood) on top of the system `WKWebView`. It ships no browser engine
of its own.

> **Status: early.** The everyday browser and the first developer features are there. See
> [the roadmap](PLAN.md) and [what is and is not protected](SECURITY.md). Blood itself is pre-alpha.

## What works

**Finding your way**

- The menu button at the right of the toolbar has new tabs, windows and private windows, History,
  Bookmarks, Downloads and Settings (Cmd-,). Every command is also in the menu bar.
- The address field takes addresses and searches. DuckDuckGo is the default; Google, Bing, Brave or one of
  your own can be chosen. Nothing you type is sent before you press Return.
- A sign beside the address shows whether the connection is secure, and a line whether the page is loading.
- A command palette (Cmd-K) finds open tabs, bookmarks, history and every command from a few of
  their letters: `npw` finds New Private Window. `'exact`, `^start`, `end$` and `!not` work too.

**Tabs and windows**

- Tabs at the side or on top (Opt-Cmd-S). Right-click one to duplicate, pin, mute or close it, close the
  others, or move it to a window of its own. Drag to reorder.
- Tabs come back after a restart, and closed ones with Cmd-Shift-T. Private windows never do.
- Private windows are dark, say so, and save nothing.
- The start page is a search box and your first eight bookmarks.
- Tabs show each site's icon. Only the site itself is asked for it, and none is kept from a private window.
- Tabs out of sight for 30 minutes sleep to free memory, and load again when chosen. A tab that plays
  media, uses the camera or microphone, or holds text you typed stays awake.

**Pages**

- Right-click links, images, chosen words or the page for what can be done with them.
- Find, zoom, print (Cmd-P), and save as a web archive (Cmd-S), PDF or Markdown (Cmd-Shift-S).
- Reader mode (Cmd-Shift-R) shows an article without the page around it.
- CSV, TSV, Markdown, YAML and Mermaid files open laid out, with a "Show raw" switch. Mermaid diagrams
  are drawn inside Markdown too; only flowcharts for now.
- "What changed?" (Cmd-Shift-D) for pages you choose to watch. Vein keeps the last two versions of their
  text on this Mac, never from a private window. It compares when you visit, not in the background.
- Downloads go to the folder you choose, marked so macOS checks them. Vein never opens one.

**Safety**

- Vein asks, site by site, before a page uses the camera, the microphone or your location.
- Ads and trackers are blocked before the first page loads, using
  [EasyList and EasyPrivacy](filterlists/README.md) by The EasyList authors.
- Blocking can be switched off for one site, and Vein remembers it.
- If the block rules cannot be loaded, Vein loads nothing and says why.
- Certificate checks are WebKit's defaults, and nothing in Vein can override them.
- Sites that use the browser's own password prompt work. Vein does not save or fill in passwords; see
  [what password managers can do](docs/passwords.md).
- HTTPS first. An `http://` address is tried over HTTPS; if that fails, a warning comes before plain
  HTTP, once per site and window. Only this Mac (`localhost`) is exempt. The app bundle allows
  plain HTTP for web views only, in `Info.plist`.

## Requirements

- A Mac with Apple Silicon, macOS 15 or later. Developed and tested on macOS 26.7 only.
- Xcode or the Xcode Command Line Tools. Without Xcode the app builds, but its controls take your accent
  color instead of crimson.
- Blood 0.0.22. Follow [Blood's install steps](https://github.com/anomalyco/blood#get-started), and
  read the install script before running it. Its `--version 0.0.22` option picks this release.
- Python 3, only for the end-to-end test.

## Build and run

From the repository root, with `blood` on your `PATH` (the installer puts it in `~/.blood/bin`):

```sh
blood run                          # open the browser
blood build vein.main -o vein      # or build a binary, then run ./vein
```

Quit with Cmd-Q or the window's close button. Every other shortcut is in the menus.

### The app bundle

```sh
scripts/build-app.sh               # builds build/Vein.app
open build/Vein.app
```

The script renders the icon from [assets/icon/](assets/icon/), adds
[Info.plist](packaging/Info.plist) and the licenses, and signs the app ad hoc. An ad-hoc signature
is fine on the Mac that built it, though macOS may ask again about the camera, the microphone and the
location after each build; other Macs will refuse it until the app is signed with a
Developer ID and notarized.

Only the app can be the default browser or use the camera and microphone; a plain binary cannot.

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
| `--url URL` | Open this page instead of the homepage or the tabs from last time |
| `--filters FILE` | Also apply the Adblock filters in this file |
| `--site-off DOMAIN` | Switch blocking off for this site, this run only; repeatable |
| `--data-dir DIR` | Keep compiled rules and settings here instead of `~/Library/Application Support/Vein` |
| `--sleep-after SECONDS` | How long a tab must be out of sight before it sleeps (what Settings says; 1800 at first) |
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
tests/caps_test.sh          # what the compiler refuses the packages under pkg/
```

The first build downloads the Blood packages named in `package.lock` from the Blood repository, each at a
fixed version and hash. `verify` is for the tests and is not part of the browser. `blood lint` also lints
these packages, so look only at findings in Vein's own files.

The end-to-end tests need a logged-in macOS session, but no window appears. The blocking test serves
a page from a local server and reads the server's log to see which requests arrived. It checks that the
committed rules match the lists, that requests arrive when blocking is off and not when it is on,
exceptions, `$` options, the off switch, caching and the failure path. `tests/measure.py` reports size, launch time and memory for a built binary; see
[the results so far](docs/measurements.md).

## How blocking works

`pkg/filters` turns Adblock filters into WebKit content rules. A filter that cannot be expressed
exactly is skipped; [the report](filterlists/REPORT.txt) counts them. The converted rules are built
into the binary, compiled by WebKit when they first run or change, and attached to the web view
before it exists. WebKit enforces them.

## Layout

| File | Contents |
|---|---|
| `main.blood` | Entry point and event loop |
| `options.blood` | Command-line options |
| `pkg/` | Packages that only compute: no files, no network, no C |
| `pkg/address/` | What was typed, search engines, web addresses, HTTPS first, who may ask for what |
| `pkg/filters/` | Adblock filters to content rules, and Vein's own filters |
| `pkg/records/` | History, bookmarks, settings, open tabs, permissions and sites as text; safe file names |
| `pkg/pages/` | The pages Vein writes itself, reader mode included |
| `pkg/search/` | Fuzzy search for the command palette and lists |
| `pkg/viewers/` | CSV, Markdown, YAML and Mermaid files as pages |
| `pkg/changes/` | What changed between two versions of a page's text |
| `pkg/session/` | Rules for tabs, private windows and permissions, with their model check |
| `tools/convert.blood` | Regenerates the bundled rules |
| `filterlists/` | EasyList and EasyPrivacy, their license and the converted rules |
| `blocking.blood` | Loading the rules, and refusing to browse if that fails |
| `files.blood`, `sites.blood` | Vein's own files; the one of sites with blocking switched off |
| `browser/` | The browser: state and events, commands and menus, the window |
| `browser/settings.blood` | The Settings window |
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
