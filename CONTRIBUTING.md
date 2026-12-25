# Contributing

Contributions are accepted under the [Apache License, Version 2.0](LICENSE), as its section 5
describes.

## Ground rules

- Vein stays small and fast, blocks ads by default, targets macOS only and uses the system
  `WKWebView`.
- Keep logic in Blood. Use Objective-C only where the bindings cannot do the job, and say why at the
  top of the file.
- Never weaken or override certificate checks.
- Blood is pre-alpha: check syntax and APIs against its repository at the version pinned in
  `workspace.blood`.
- Code that reads what a site sends goes in a package under `pkg/`, with `caps: []`, no FFI, no `needs`,
  a size limit and a property test. See [SECURITY.md](SECURITY.md).

## Before sending a change

```sh
blood check && blood lint && blood test
tests/caps_test.sh && tests/blocking_test.sh && tests/browser_test.sh
```

- `blood lint` also lints the `verify` package; only findings outside it count.
- Put unit tests in a `*_tests.blood` file beside the code.
- A change to blocking needs the end-to-end test.
- After changing the converter or `pkg/filters/vein_filters.blood`, regenerate the rules
  ([how](filterlists/README.md#updating)) and commit the result.
- A converted filter must mean exactly what it meant; otherwise skip it with a reason.
- A new Objective-C class, selector or C function must be listed in `package.blood`; run
  `scripts/ffi-symbols.sh`.
- Say what you ran and what you did not.
