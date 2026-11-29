# HyperSpace

[![Build and test](https://github.com/brosiog/hyperspace/actions/workflows/ci.yml/badge.svg)](https://github.com/brosiog/hyperspace/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A small native macOS menu bar app that turns **Caps Lock into Hyper** (Control + Option + Shift + Command). Arrange windows, open or focus applications, show/hide apps, and run Apple Shortcuts with configurable Caps Lock chords. macOS 13 or later; no third-party libraries, accounts, or network requests.

## Run

Open `dist/HyperSpace.app` after building, or move it into Applications first. Open **Settings** from its ⌘ menu bar icon. Allow **Accessibility** and **Input Monitoring** in System Settings → Privacy & Security, then click **Recheck permissions**. macOS may require quitting and reopening after a permission change. Keep the app at a stable location so permissions continue to match it.

On newer macOS versions, Accessibility appears as **Device Control and Data Access**. HyperSpace checks whether its actual keyboard filter is usable; a successful Accessibility-authorized filter does not require a second, redundant listen-only grant.

If System Settings shows HyperSpace enabled but the app cannot use that access, the entry may refer to an older copy with a different code-signing identity. Remove HyperSpace with **−**, add the current app again with **+**, and use **Restart HyperSpace** in Preferences. **Show current app in Finder** reveals the exact copy to select. This renewal is needed once when upgrading an older ad-hoc build to the persistent signing identity introduced in 1.0.4.

The app remains in the menu bar when its settings window closes. Enable **Launch at login** in Preferences if desired.

## Default keys

Hold Caps Lock and press:

| Key | Action |
| --- | --- |
| A / D | Left / right half |
| W | Maximize within the available desktop |
| S | Almost Full: a large, centered window |
| Q / E | Top left / top right |
| Z / C | Bottom left / bottom right |
| X | Minimize window |
| R | Restore the size before HyperSpace first arranged this window |
| V | Center window |
| N | Move to the next display |
| Tab | Focus the previous app |
| H | Hide the focused app |

Maximize and Almost Full keep windows on the desktop and respect the Dock and menu bar. They do not enter macOS full screen. Almost Full defaults to 90% of the available width and height; adjust that and the gap in Preferences. Window placement uses the screen containing the largest part of the focused window.

## Customize

Click a layout or an action’s pencil to edit it. **Record key** accepts a letter, number, punctuation, Space, Tab, arrows, or a function key. Press the key by itself while recording. Keys follow physical positions; the recorded label reflects your keyboard layout at the time. Enabled duplicate chords are rejected. Bindings can be disabled or removed.

**Try action** runs the edited action on the last focused application without changing the saved binding.

Use **Add action** for:

- **Open or focus app:** launch an application if needed, or bring it forward.
- **Focus running app:** bring an app forward only if it is already running.
- **Show / hide app:** focus an app, then hide it on the next invocation when it is frontmost. This does not close its windows.
- **Previous app:** switch between the last two foreground apps.
- **Hide focused app:** reveal the app behind it.
- **Run Apple Shortcut:** enter the exact name of an existing Shortcut. The app runs `/usr/bin/shortcuts run` with a literal argument, and reports failures in Settings.

Unassigned Caps chords pass through as all four Hyper modifiers for shortcuts in other apps. Pressing and releasing Caps Lock alone does not toggle capitalization. **Pause Hyper key** and **Quit** restore its previous mapping. Your other HID mappings are preserved.

Settings save locally in macOS UserDefaults under `local.hyperspace.mac`. Preferences supports JSON import/export. Import validates the whole file before replacing settings and preserves the current enabled/paused state.

## Build and test

### Package for another Mac

Run `bash scripts/package.sh` to build both Apple silicon and Intel slices,
combine them before signing with the existing persistent identity, and create
`dist/HyperSpace-1.0.4-universal.dmg` plus a versioned ZIP and SHA-256 manifest.
The legacy `dist/HyperSpace.zip` is refreshed too. The DMG contains only the app,
an Applications shortcut, and `INSTALL.txt`; no signing keychain or source files
are distributed. See [installation instructions](INSTALL.txt) for first-launch
approval, per-Mac privacy permissions, updates, and removal. This locally signed
release is not Developer ID signed or notarized, so Gatekeeper may reject it
until a trusted recipient explicitly approves it; managed Macs may forbid that.
`bash scripts/build.sh --universal` builds just the universal app; the default
`bash scripts/build.sh` still targets the host architecture.
Run `bash scripts/test-package.sh` after packaging to verify checksums, mount the
DMG read-only, extract the ZIP, simulate copying the app out of the image, and
verify both architecture signatures and the exact app payload allowlist. It does
not launch the app, change keyboard mappings, or grant privacy permissions.

### Developer workflow

Install Apple’s Command Line Tools if needed:

```sh
xcode-select --install
```

From this folder:

```sh
bash scripts/build.sh
bash scripts/test.sh
```

The unit suite uses Swift Testing and needs Swift 6 or newer. For the optional keyboard integration test, pause HyperSpace first, then run `bash scripts/test-remapping.sh`. It briefly remaps Caps Lock, verifies exact restoration, and checks the watchdog using a disposable test process.

The build creates and locally signs `dist/HyperSpace.app`. It targets the host CPU architecture. By default, the first build creates a persistent local signing certificate in a dedicated, password-protected keychain under `.local-signing/`. Later builds reuse that exact certificate, with a designated requirement pinned to its fingerprint and the bundle identifier, so changing executable code does not change the app’s permission identity. The certificate is not added to the system or user trust store. The keychain is unlocked only for signing, then locked again.

Keep `.local-signing/` private and preserve it across builds and build-cache cleanups; it is excluded from Git and from the packaged app. Back it up securely if you want to preserve this identity when moving the project. If signing data is incomplete or signing fails, the build stops and leaves the existing packaged app intact. It does not silently generate a replacement certificate or fall back to ad-hoc signing. A different certificate or bundle identifier requires approval again. Apple describes how designated requirements identify app updates in [macOS Code Signing In Depth](https://developer.apple.com/library/archive/technotes/tn2206/).

Run `bash scripts/test-signing.sh` to verify that changed executables retain the same designated requirement and an unrelated signature cannot satisfy it. For Apple-trusted distribution without manual first-launch approval, use your own Developer ID and a complete hardened-runtime signing/notarization workflow; the packaging script does not perform notarization. `HYPERSPACE_SIGN_IDENTITY` overrides the local identity. Setting it explicitly to `-` opts back into ad-hoc signing and its per-build permission resets. Changing from the persistent local certificate to Developer ID also changes the permission identity.

Open `Package.swift` in Xcode to work on the project. This package targets macOS 13+ and uses SwiftUI, AppKit, Core Graphics, Accessibility, and ServiceManagement.

## Contributing

Bug reports, feature ideas, documentation fixes, and code contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for the development workflow and [the Code of Conduct](CONTRIBUTOR_COVENANT.md) for community expectations. Please use the issue templates when reporting a bug or suggesting an improvement.

## Keyboard recovery and limits

Caps Lock is temporarily remapped to F18 through Apple’s `hidutil`, so F18 is reserved while the app runs. A lightweight helper checks for the main process exiting and restores the previous Caps mapping, including after a force quit. A recovery record is stored at `~/Library/Application Support/HyperSpace/remap-recovery.json`. The app also reapplies its mapping if reconnecting a keyboard removes it, and pauses if another utility takes over Caps Lock.

For manual recovery after an abnormal exit:

```sh
"dist/HyperSpace.app/Contents/MacOS/HyperSpace" --restore-caps-lock
```

Quit HyperSpace before manually restoring. A Mac restart clears `hidutil` session mappings as well. Avoid assigning Caps Lock in another keyboard manager at the same time.

macOS Secure Input and the lock/login screen can prevent event taps from receiving keys. Release Caps Lock before leaving secure input. Some apps impose minimum window sizes or do not expose standard Accessibility windows; those may refuse a requested size. Native full-screen windows must leave full screen before arranging. Restore history is in memory, per window, and resets when HyperSpace quits.

Version 1.0.3 applies window layouts immediately, without animation waits, sleeps, or polling. It temporarily suspends `AXEnhancedUserInterface` if enabled, applies size and position directly, corrects display constraints with bounded immediate retries, verifies the resulting frame, and restores the prior Accessibility mode. Settings transitions and automatic settings-window animations are also disabled. macOS controls system animations such as minimizing to the Dock and switching Spaces. See the [window manager compatibility discussion](https://github.com/rxhanson/Rectangle/blob/main/Rectangle/AccessibilityElement.swift) and [Mozilla’s related tiling report](https://bugzilla.mozilla.org/show_bug.cgi?id=1909214). Version 1.0.2 also refreshes permission capabilities when returning from System Settings and provides permission renewal and restart controls.

Apple API references: [key remapping](https://developer.apple.com/library/archive/technotes/tn2450/), [Core Graphics events](https://developer.apple.com/documentation/coregraphics/cgevent), [login items](https://developer.apple.com/documentation/servicemanagement/smappservice), and [running Shortcuts](https://support.apple.com/guide/shortcuts-mac/run-shortcuts-from-the-command-line-apd455c82f02/mac).
