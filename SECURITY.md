# Security

Vein is early software, and Blood, the language it is written in, is pre-alpha. Nobody outside the
project has reviewed either for security.

## Reporting a problem

Use **Report a vulnerability** on the repository's Security tab, not a public issue.

## What Vein does

- **Certificates.** WebKit's checks stand: Vein passes every certificate challenge straight back to it.
  A page with a refused certificate has no "continue" button.
- **HTTPS first.** Plain HTTP needs your word, once per site and window. This Mac is exempt. If you typed
  `http://` yourself and the site's certificate fails, the warning says so before it offers plain HTTP. If
  you did not, it is not offered.
- **Passwords.** When a server asks for a name and password, the prompt names the server, and only the
  server of the page itself may ask. What you enter goes from the prompt to WebKit, which keeps it in
  memory until you quit. Vein never writes it to disk, the keychain or a log. A password inside an address
  is removed before the address is shown or remembered.
- **Blocking fails closed.** If the block rules cannot be loaded, no page is loaded.
- **Private windows** keep cookies and caches in memory and write no history and no site choices.
  WebKit compiles block rules only into a file, so switching blocking off for a site in a private
  window writes one, which Vein removes at once. Bookmarks and downloads you make there, saved Markdown included, are kept.
- **Watched pages** are the ones you choose for "What changed?". The last two versions of their text are
  kept until you stop watching.
- **Downloads** get a safe name, are marked so macOS checks them, and are never opened by Vein.
- **Vein's own pages** (errors, warnings, reader mode, file viewers) run no scripts, and all text from
  sites is escaped. Raw HTML in a Markdown file is shown as text.
- **Size limits** apply to everything a site or a file supplies: addresses, titles, messages, articles,
  file names, filters, downloads at once, and Vein's own files.

## What Blood protects

- Blood is memory safe outside its bindings to C, so a mistake in a parser is not a memory error.
- A function must declare the access it uses: files, network, environment, C. The compiler refuses one
  that does not.
- The packages under `pkg/` read what sites send: addresses, filters, titles, file names, articles.
  They have `caps: []` and no bindings to C, so the compiler refuses to let them open anything for
  themselves.

`caps: []` does not cover one case: a function that says `needs { std.sys.Fs }` may use its *caller's*
access to files, and the compiler accepts it. `tests/caps_test.sh` therefore also fails if a function
in these packages needs anything at all. It shows, too, that the compiler refuses the other cases.

## What it does not protect

- **Caps are not a sandbox.** They are checked when Vein is built. Nothing enforces them while it runs,
  and a bug in the compiler or in a binding to C is outside them.
- **WebKit** parses and runs the web. It is Apple's code in processes of its own, updated with macOS.
  Vein is exactly as safe as the WebKit on your Mac: install system updates.
- **The shims** in `shim/` are Objective-C, and `cocoa.blood` declares C and Objective-C calls. Neither
  is checked by Blood. A wrong declaration can corrupt memory.
- **The main package** (`main.blood`, `browser/` and the files beside them) has files, environment,
  clock and C, because it is the browser.
- Vein does not run in the macOS App Sandbox. It has all the access your account has.
- History, bookmarks, site choices and watched pages are plain, unencrypted files in `~/Library/Application Support/Vein`.

## How it is tested

- Property tests give the parsers random text built from the pieces most likely to break them.
- A model check visits every state that two windows of up to three tabs can reach, and shows that the
  right tab stays in front and that nothing from a private window is saved. It checks the rules in
  `pkg/session`; `tests/browser_test.sh` and `tests/blocking_test.sh` check the browser that uses them.
