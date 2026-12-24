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
- Stop after the first milestone and explain how to try it.
- Show any install script and wait for an OK before running it.

## Reference
- Blood repo clone: `../blood-ref` (read-only reference, checked out at tag `v0.0.22`).
- Read first: `AGENTS.md`, `skills/blood/SKILL.md`, `docs/guide/ffi.md`, `docs/guide/packages.md`,
  `pkg/objc/`, and `pkg/ui/package.blood` (how `.m` files are compiled).

## Build and run
- `~/.blood/bin/blood` (not on PATH; do not edit the shell profile).
- `blood check`, `blood lint`, `blood test`, `blood run`.
- `blood run vein.main -- --smoke` loads the home page, prints URL and title, and exits (1 if nothing loaded).

## Notes
- No `.m` shim: `@objc` bindings in `cocoa.blood` cover AppKit and WebKit, including `NSRect` by value.
- No `pkg/objc` dependency: in v0.0.22 `blood check` refuses its `class_builder.blood` for external
  packages. Revisit when delegates are needed (ad-block rule compile, navigation).
