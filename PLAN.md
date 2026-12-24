# Plan: first milestone

One window that loads https://example.com.

1. Install Blood v0.0.22 (waiting for approval of the install script). Verify: `blood --version`.
2. Hello project. Verify: `blood check`, `blood test`, `blood run`.
3. FFI probe: depend on `objc`, call one Objective-C method from Blood. Verify: it runs.
4. Window: NSApplication + NSWindow from Blood, linking AppKit. Verify: the window appears.
5. Web view: add WKWebView (link WebKit) and load the URL. Verify: the page renders.

For steps 4 and 5, try Blood's `@objc` bindings first. If they get awkward (likely spots:
passing `NSRect` by value, app delegate callbacks, the run loop), move only that glue into a
small `.m` shim listed under `ffi.macos.c_sources`, and record why.

Certificate checks stay at the WKWebView defaults: no authentication-challenge override.

Later, not in this milestone: ad blocking (likely `WKContentRuleList`), address bar,
navigation, `.app` bundle, measuring size and speed.

## Status: first milestone built (2026-12-24)
Steps 1-5 ran. No shim was needed. Step 3's `objc` dependency was tried and dropped (see CLAUDE.md).
Not yet checked by eye: the rendered window. Not yet tried: close button and Cmd-Q.
