# Passwords in Vein

Vein stores no passwords and will not build a store of its own. This is what Apple and password managers
allow in a Mac browser made on `WKWebView`, from their documentation in December 2026. Nothing here was tried
in Vein yet unless it says so.

| Way | What it needs | State |
|---|---|---|
| Copy and paste from any manager | Nothing | Works today |
| KeePassXC Auto-Type | Accessibility and Screen Recording permission for KeePassXC; it matches the window's title, which is the page's | Should work; to be tried |
| 1Password Universal Autofill (Cmd-\) | A validly signed browser; it has refused one that was signed ad hoc | Needs a Developer ID |
| iCloud Passwords, filled by macOS | Apple offers this to an app for its own sites only, not to a browser for every site | Not possible |
| Passkeys | The `com.apple.developer.web-browser.public-key-credential` entitlement, which Apple grants to browsers on request, for an organization's developer account | Needs Apple's approval |
| Extensions from 1Password, Bitwarden or iCloud Passwords | `WKWebExtension` (macOS 15.4 and later). DuckDuckGo's Mac browser does this | The complete answer, and a project of its own |

A Developer ID signature comes first for almost everything. After that, `WKWebExtension` with a short list
of password managers would let them fill in and save passwords without Vein ever holding one.

Sources:
[Password AutoFill](https://developer.apple.com/documentation/security/password-autofill),
[the passkey entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.web-browser.public-key-credential),
[1Password in other browsers](https://support.1password.com/additional-browsers/),
[WKWebExtension](https://developer.apple.com/documentation/webkit/wkwebextension),
[KeePassXC](https://keepassxc.org/docs/KeePassXC_UserGuide).
