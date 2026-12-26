# Roadmap

Vein is a fast, lightweight Mac browser for developers, built in Blood on `WKWebView`, with ad
blocking on by default.

## Phase 1: everyday browser

- [x] Address bar with search, back, forward, reload and loading progress
- [x] Tabs with the standard shortcuts, and reopening a closed tab
- [x] Copy, paste and the standard menus
- [x] HTTPS first, with a clear warning before plain HTTP
- [x] Per-site ad blocking switch
- [x] History, bookmarks, downloads, find in page, zoom and private windows
- [x] Parsers and rules in their own packages with `caps: []`, and a test that the compiler rejects
      anything more
- [x] Property tests for the parsers; a model check of the tab and private window rules
- [x] Size limits on everything that comes from a site or a file
- [x] `SECURITY.md`

## Phase 2: developer features

- [x] Cmd-K fuzzy search over tabs, history, bookmarks and actions
- [x] Viewers for CSV, Markdown, YAML and Mermaid, with "show raw"
- [x] Save page as Markdown
- [x] "What changed?" for chosen pages: local snapshots, never from private windows
- [x] Sleeping inactive tabs

## Everyday polish

- [x] Menu button, labelled New Tab button, private windows that look private
- [x] Settings window, choice of search engine, start page with a search box
- [x] Duplicate, pin, mute, move and restore tabs; tabs at the side or on top
- [x] Right-click menus for tabs, pages, links and images
- [x] Icons from the site alone
- [x] Print, and save as a web archive or PDF
- [x] Camera, microphone and location, asked per site
- [x] Lock, loading line, crimson accent, light and dark mode
- [x] Settings with a toolbar; lists with search, icons and dates; a start page with favorites
- [ ] Password managers: see [the options](docs/passwords.md)

## Phase 3: AI sidebar

- [ ] Summarize and ask about the current page, only when asked, never from private windows
- [ ] Swappable provider, with the API key in the macOS Keychain and never in the repository or logs
- [ ] Page text is untrusted: its instructions are not followed and it can cause no action
- [ ] The AI code has no access to history or files

## After phase 3

- [ ] A design, and only a design, for WebAssembly extensions with visible permissions

## Also done

- EasyList and EasyPrivacy, converted by Vein
- App icon and `.app` bundle
- Reader mode

## Later

- Update the bundled lists regularly; they ask to be refreshed every 4 days.
- Convert more filters: `domain=` filters that also cover frames are skipped today.
- Element hiding.
- Viewers for files sent as `application/yaml`, which WebKit downloads, and for Mermaid diagrams other than
  flowcharts, which Blood's `mermaid` cannot draw.
- Screen sharing, notifications and protected video: not looked into yet.
- Developer ID signing and notarization for the `.app`.

App size, launch time and memory are measured after each phase; see
[the results](docs/measurements.md).
