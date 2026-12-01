# Salad 🥗

**Keyboard shortcuts for every button on your Mac.** Press a hotkey, a short label appears on every button, link and field on screen, and typing a label clicks it. Salad also lets you fuzzy-search on-screen controls, scroll with `h j k l`, and navigate Mission Control from the keyboard.

Free and open source (GPL-3.0). No trial, no license key, no telemetry.

> **Status: beta (0.9), heading for 1.0.** Press your label shortcut and labels appear on the controls of the app in front of you, including web pages and Electron apps: type a label to click it. Press `/` to search controls by their text, or Space to scroll with the keyboard. There's also a menu command palette, a grid to click anywhere, Mission Control labels and optional vision. See [PLAN.md](PLAN.md) for the full roadmap.

## Keys

| Where | Key | Does |
|---|---|---|
| Anywhere | Tap Right ⌘ (⇧⌘Space before macOS 27) | Show labels (press again to hide) |
| Labels | a label's letters | Click it |
| Labels | `/` | Switch to search |
| Labels | Space (nothing typed) | Switch to scroll mode |
| Labels | `,` | Switch to the menu command palette |
| Labels | Tab | Switch to the grid (click anywhere) |
| Search | letters | Filter by text (`*` or `;` shows everything) |
| Search | Tab / ↓ / ⌃N, ⇧Tab / ↑ / ⌃P | Next / previous match |
| Search | Shift + a label's letters | Jump to that match |
| Search | `?` | Show what the focused match can be searched by |
| Labels, search | Return (or the last letter of a label) | Click · with ⇧ right-click · ⌘ ⌘-click · ⌥ hover · ⌃ focus |
| Labels, search | Return again right after a click | Double-click |
| Labels | ⌥⇧ + a label | Start a drag; then pick where to drop it |
| Labels | `.` | Do the last action again on the same control |
| Menus | letters, ↑↓, Return | Search the front app's menu commands and run one |
| Grid | q w e / a s d / z x c | Zoom into that part of the screen; Space click, ⇧Space right-click, Return double-click, Delete back |
| Labels, search | Delete / Esc | Undo a letter / cancel |
| Scroll | h j k l (hold) | Scroll left, down, up, right · add ⇧ to go faster |
| Scroll | d / u | Half a page down / up |
| Scroll | gg / G | Top / bottom |
| Scroll | Tab / ↓ / ⌃N, ⇧Tab / ↑ / ⌃P, 0–9 | Next / previous / numbered scroll area |
| Scroll | Esc | Done (the pointer goes back where it was) |

## Settings

Open them from the menu bar icon → **Settings…**, or by opening Salad again (for example from Spotlight) if you've hidden the icon. Everything applies immediately and is saved to `~/.config/salad/config.json`, which you can also edit by hand or keep in your dotfiles: changes to the file apply as soon as it's saved.

- **General**: launch at login, show or hide the menu bar icon, and pause Salad.
- **Shortcuts** for labels, search and scrolling: any key combination, or a modifier tapped on its own (once or twice). Only the label shortcut is set out of the box: a tap of Right ⌘ on macOS 27, where Siri's Visual Intelligence can also use ⇧⌘Space, and ⇧⌘Space on earlier versions. The welcome tour lets you pick another.
- **Hyper key**: Caps Lock becomes ⌃⌥⇧⌘, so shortcuts like Hyper F rarely conflict with other apps. Caps Lock goes back to normal when you turn it off or quit Salad.
- **Labels**: the letter order (home row first, alphabetical or your own), whether labels all have the same length (`ff fj fd …`, the default) or are as short as possible, matching by key position on non-QWERTY layouts, and where labels sit. Labels go to controls top to bottom, left to right.
- **Appearance**: Classic, Dark, Light, High contrast and Glass themes, size, corner radius, opacity.
- **Click chain**: labels come back after a click opens a menu (or after every click), so you can click through menus and dialogs in one go.
- **Stable labels** (off by default): a control you clicked with a two-letter label keeps it next time. Rename or forget them in Settings.
- **Stats** (off unless you turn them on): clicks, time saved and the apps you use Salad in most, kept only on your Mac.
- **Mission Control**: labels on every window thumbnail (with its app's icon) and desktop, shown as soon as Mission Control opens if you like.
- **Instant desktop switching** (experimental, off by default, macOS 26 and earlier): ⌃← and ⌃→ switch desktops without the slide animation.
- **Vision** (off by default, needs Screen Recording permission): reads the window in front of you on your Mac to label controls apps don't expose to accessibility. Text recognition is built in; an optional detector model finds icon-only buttons (see [vision/](vision/README.md)).
- **Scrolling** speeds, **sounds**, **ignored apps** and **per-app** settings.

## Automation

Salad answers `salad://` URLs, so Shortcuts, launchers and scripts can drive it: `labels`, `search`, `scroll`, `palette`, `grid`, `settings`, `pause`, `resume`, `tour`. There's also a small command-line tool:

```bash
ln -s /Applications/Salad.app/Contents/Resources/bin/salad /usr/local/bin/salad
```

```bash
salad palette
```

To see why something did or didn't get a label, open **Settings → Advanced → Accessibility Inspector**. It's the most useful thing to attach to an app compatibility report.

## Requirements

- macOS 14 Sonoma or later
- Accessibility permission (Salad reads and clicks on-screen controls, and never sends anything off your Mac)

## Install

Download `Salad-<version>.dmg` from the [Releases](https://github.com/AriaTofighi/salad/releases) page and drag Salad to Applications. The full guide, including checking the download, is in [docs/install.md](docs/install.md). How well it works in each app is in [docs/compat.md](docs/compat.md).

Salad isn't notarized by Apple, so macOS blocks it the first time it's opened. To allow it, do either of these:

- Open Salad once, then go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
- Or run:

  ```bash
  xattr -dr com.apple.quarantine /Applications/Salad.app
  ```

Every release lists SHA-256 checksums and has a GitHub build-provenance attestation, so you can check the download is the one CI built:

```bash
gh attestation verify ~/Downloads/Salad-1.0.0.dmg --repo AriaTofighi/salad
```

## Build from source

You need the Xcode Command Line Tools (Swift 6) or Xcode 16+. On macOS 27, install Xcode: the macOS 27 SDK needs Xcode's SwiftUI macro plugin, so with only the Command Line Tools the Makefile builds against their macOS 26 SDK instead.

```bash
make cert   # one time: creates a self-signed "Salad Code Signing" certificate
make run    # builds build/debug/Salad.app and launches it
```

`make cert` matters: macOS ties Accessibility permission to the app's signature. Without a stable certificate the app is ad-hoc signed, and you'd have to re-grant permission after every build.

Other targets:

| Command | What it does |
|---|---|
| `make build` | Debug build of the binary |
| `make test` | Unit tests (Swift Testing) |
| `make app` / `make release` | Assemble and sign `Salad.app` (debug / release) |
| `make lint` / `make format` | Check / apply `swift format` |

You can also open `Package.swift` in Xcode.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Bug reports about specific apps are especially useful: there's an issue template for them.

## License

[GPL-3.0-or-later](LICENSE). © 2026 Salad contributors.
