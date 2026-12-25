# Vein

A web browser for macOS, written in the Blood language.

## Goals
- Extremely lightweight and fast.
- Blocks ads by default.
- macOS only.
- Engine: the system WKWebView. No custom engine, no bundled Chromium.

## Rules
- Write a short plan first, then build in small steps and verify each one (see PLAN.md).
- Keep logic in Blood. If the Objective-C bindings are awkward, use a small `.m` shim and say why.
- Never disable certificate checks.
- Don't say something works unless you ran it.
- Blood is new and pre-alpha. Never guess syntax; check it against the reference repo.
- Stop after each milestone and explain how to try it.
- Show any install script and wait for an OK before running it.

## Open source
- This repository will be public. Keep code tidy, keep README.md and CONTRIBUTING.md true, and keep
  local paths and unreviewed drafts out of commits.
- No `Co-Authored-By` lines in commits.

## Reference
- Keep a clone of the Blood repo beside this one (`../blood-ref`, at tag `v0.0.22`), read-only.
- Read first: `AGENTS.md`, `skills/blood/SKILL.md`, `docs/guide/ffi.md`, `docs/guide/packages.md`,
  `pkg/objc/`, and `pkg/ui/package.blood` (how `.m` files are compiled).

## Build and run
- `blood` is in `~/.blood/bin`; do not edit the shell profile to add it.
- `blood check`, `blood lint`, `blood test`, `blood run`.
- `scripts/build-app.sh` builds `build/Vein.app`.
- `blood run vein.main -- --smoke` loads the start page, prints URL and title, and exits (1 if nothing loaded).
- `tests/caps_test.sh` shows that the packages under `pkg/` can reach nothing. Run it after touching one.
- `tests/blocking_test.sh` and `tests/browser_test.sh` run a Vein that never appears on screen, against
  a local server. Test this way; do not open windows. `VEIN=binary` skips the build.

## Notes
- Fail closed: if the rule list does not compile, load nothing, say why, exit 2.
- Filter lists and converted rules live in `filterlists/` (CC BY-SA). Regenerate with
  `blood run vein.tools.main -- filterlists`. Skip any filter that cannot be converted exactly.
- `shim/` turns delegates, KVO and completion blocks into events (`shim/events.h`). `browser/browser.blood`
  handles them one at a time and holds all state. Decisions belong in Blood, never in the shim.
- Code that reads untrusted text goes in `pkg/`: `caps: []`, no FFI, no `needs`, a size limit and a
  property test. `caps: []` alone lets a function borrow its caller's access, so `needs` is banned there.
- Other Blood packages come from the official repository at this tag only, pinned in `package.lock`, with
  `caps: []`. Ask before adding one.
- `browser/settings.blood` is the Settings window. A new setting goes in `pkg/records/settings.blood` (its
  values and limits), then `Control` and `fill_settings`.
- Hidden runs must never make macOS ask something on the screen: no camera, microphone, CoreLocation, print
  sheet or menu. Shims check for a visible window and use what the test script gave them.
- Private WebKit names are allowed only where no public API does the job. Check that they exist at run time,
  name the header they are from in the shim, and list them in SECURITY.md.
- After changing a binding in `cocoa.blood`, run `scripts/ffi-symbols.sh`.
- No `pkg/objc` dependency: it fails `blood check` and `blood lint` from an outside project.
