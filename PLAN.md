# Salad — Implementation Plan

> **Salad** is a free, open-source macOS utility that gives every button, link, and control on screen a keyboard shortcut. Press a hotkey, labels appear over everything clickable, type a label, and it gets clicked. It also has fuzzy search over on-screen UI, keyboard scrolling, Mission Control navigation, and on-device vision for controls that apps don't expose to accessibility.
>
> No trial, no license keys, no telemetry, no nag screens. All of it is free, forever.

---

## 0. Ground rules

1. **Clean-room implementation.** We build from publicly observable behaviour and Apple's public documentation. We do not decompile, copy, or reuse anyone else's code, assets, icons, sounds, copy text, or trademarks. Names, strings, and identifiers in the codebase are Salad's own.
2. **Privacy first.** Nothing leaves the machine. Stats are opt-in and stored locally. Vision runs on-device. The only network calls are update checks (Sparkle appcast) and the optional vision-model download, and both can be turned off.
3. **Performance is a feature.** Labels must feel instant. Every subsystem has a latency budget (§9).
4. **Everything is configurable, and the defaults are good.**
5. **License: GPL-3.0-or-later.** Forks and redistributions must stay open source. Every source file starts with `// SPDX-License-Identifier: GPL-3.0-or-later`. The root `LICENSE` holds the unmodified license text from gnu.org. Dependencies must be GPL-compatible (Sparkle is MIT, which is fine). Contributions are accepted under the same license (inbound = outbound, with a DCO `Signed-off-by` line, and no CLA).

---

## 1. Feature inventory (core features + extras)

### 1.1 Core features

| # | Feature | Summary |
|---|---|---|
| F1 | **Label mode** | Hotkey shows short letter labels on every actionable element across visible windows. Type a label (no Shift needed) to act. `Space` or `Return` clicks. |
| F2 | **Search mode** | Hotkey opens a search field. Type to fuzzy-filter elements by their text/description; spaces and case are ignored. `*` or `;` shows everything. A highlighted "focused target" can be moved with `Tab`/`↓`/`⌃N` and `⇧Tab`/`↑`/`⌃P`. Hold `Shift` and type a label to jump focus. `Return` clicks. |
| F3 | **Click actions** | `Return` = left click. `Return` twice quickly = double click. `⇧Return` = right click. `⌘Return` = ⌘-click (open in new tab). `Esc` exits. |
| F4 | **Inspector ("tutor")** | Press `?` (or hover an element) to see its searchable properties (role, title, description, value, identifier) so users learn what to type. |
| F5 | **Scroll mode** | Hotkey highlights the active scroll area with a blue border. `h/j/k/l` scroll, `Shift`+`hjkl` "dash" (fast scroll). `d`/`u` half page down/up. `gg` top, `G` bottom. `Tab`/`↓`/`⌃N` next area, `⇧Tab`/`↑`/`⌃P` previous. `0–9` jump to a numbered area. `Esc` exits. Dash speed and scroll speed are set separately (dash may be slower than normal). |
| F6 | **Click chain** | After a click, labels come back automatically so you can keep clicking (menus, multi-step dialogs). Chain stops on text inputs. |
| F7 | **Fast vs. Exhaustive detection** | Fast: a quick predicate-based query for actionable, visible elements. Exhaustive: a full accessibility-tree walk. Both are accurate in browsers. |
| F8 | **Browser & Electron support** | Chrome, Arc, Brave, Edge, Firefox, Safari, VS Code, Slack, Discord, Notion, Obsidian, Superhuman, Spotify, and others. The navigation tree is pre-warmed so it loads instantly. Chromium apps must never get flaky or cause Salad to be disabled. |
| F9 | **Native app support** | Finder, Mail, Notes, Xcode, System Settings, menu bar, Dock, menu extras. |
| F10 | **Multiple monitors** | Labels on every screen, with correct coordinates under mixed DPI and arrangements. |
| F11 | **Mission Control** | Keyboard navigation of Mission Control window thumbnails, with app icons on each thumbnail. Optional auto-activate when Mission Control opens. Must work on macOS 26 and 27. |
| F12 | **Instant space switching** | `⌃←`/`⌃→` and trackpad swipes switch Spaces without the slide animation (opt-in). |
| F13 | **Vision detection** | An on-device model finds buttons that apps don't expose to accessibility. The model is downloaded on demand from Settings. |
| F14 | **Stable labels** | An element you've clicked keeps the same label every time. Each one can be edited in Settings. |
| F15 | **Label styles** | Themes (Dark, Light, Classic yellow), Liquid Glass on macOS 26+, corner rounding, size, font, and opacity. |
| F16 | **Shortcut recorder** | Any key combination, modifier-only shortcuts (e.g. tap Right ⌘), and Caps Lock as a Hyper key. Activation shortcuts toggle (press again to dismiss). |
| F17 | **Hyper key** | Caps Lock is remapped to ⌃⌥⇧⌘ (optionally: tap alone = Esc). |
| F18 | **Ignored apps** | Salad doesn't activate (or doesn't intercept keys) in listed apps. |
| F19 | **Sound effects** | Subtle sounds for click, and for warnings (no match, permission missing). Can be toggled. |
| F20 | **Menu bar item** | Status icon showing state (active, disabled, permission missing, secure input blocking). Menu with modes, pause, settings, and quit. |
| F21 | **Onboarding** | Permission walkthrough plus an interactive practice playground. |
| F22 | **Stats page (opt-in)** | Activations, clicks, scrolls, per-app breakdown, estimated time saved. Local only. |
| F23 | **Alternative keyboard layouts** | Dvorak, Colemak, AZERTY, QWERTZ, and others are handled correctly in every mode, including overlays. |
| F24 | **Secure Input resilience** | If macOS blocks keyboard access (Secure Input), Salad still accepts label typing and tells the user which app is responsible. |
| F25 | **Auto-update + in-app changelog** | Sparkle 2 updates. The changelog is rendered in Settings → About. |
| F26 | **Launch at login** | Via `SMAppService`. |

### 1.2 Salad extras (going further)

| # | Extra | Why |
|---|---|---|
| X1 | **Completely free & open source** | No trial reminders, license keys, or activation limits. |
| X2 | **Menu command palette** | Fuzzy-search every menu item of the frontmost app (including nested submenus) and run it. Works like Help → Search, but faster and for every app. |
| X3 | **Grid fallback mode** | A recursive 3×3 (or 4×4) keyboard grid to click *any* pixel, for when neither accessibility nor vision finds the target. |
| X4 | **More actions per label** | `⌥Return` moves the mouse there (hover) without clicking. `⌃Return` focuses only. `⌥⇧Return` starts a drag, and a second label drops it. `.` repeats the last action. |
| X5 | **Per-app profiles** | Per-app label alphabet, detection mode (Fast/Exhaustive/Vision), click method (AX press vs. synthetic mouse), and chain behaviour. |
| X6 | **Dotfile config** | `~/.config/salad/config.json` with import/export and live reload, so settings can be synced across Macs. |
| X7 | **Automation** | `salad://` URL scheme, App Intents (Shortcuts.app), AppleScript, and a tiny `salad` CLI (`salad activate --mode search`). |
| X8 | **All-windows labels** | An optional mode that labels elements in every visible window on every screen, not only the focused one, so you can switch app + click in one go. |
| X9 | **Window/app switcher labels** | Labels on windows themselves (focus a window by label), even outside Mission Control. |
| X10 | **Accessibility of Salad itself** | Colour-blind-safe themes, large label sizes, high-contrast mode, VoiceOver announcements of matches, and full localisation. |
| X11 | **AX Inspector (dev tool)** | A built-in debug panel that shows the raw accessibility tree, timings, and why an element was or wasn't labelled. Makes community bug reports useful. |
| X12 | **Community app-quirks file** | A JSON rules file (bundle-ID → quirks) that contributors can PR without touching Swift code. |

---

## 2. Technology choices

| Concern | Choice | Notes |
|---|---|---|
| Language | Swift 6 (strict concurrency) | |
| UI | AppKit for overlays/panels, SwiftUI for Settings, onboarding, and stats | Overlays must be AppKit + Core Animation for speed. |
| Min OS | **macOS 14 Sonoma** | This gives `@Observable`, `CADisplayLink` on macOS, and `SCScreenshotManager` everywhere with no fallbacks. The audience is technical users on recent macOS. Liquid Glass (macOS 26+) is gated with `if #available`. |
| Project | **SwiftPM only** (`Package.swift`) + `Scripts/bundle.sh` to assemble and sign `Salad.app` | No generated Xcode project. It builds with just the Command Line Tools, and Xcode can open `Package.swift` directly. `make` wraps the common tasks. |
| Updates | Sparkle 2 (EdDSA-signed appcast on GitHub Pages) | |
| Charts | Swift Charts | Stats page. |
| Lint/format | `swift format` (bundled with the Swift 6 toolchain, config in `.swift-format`) | `make lint` is enforced in CI. No extra tools to install. |
| CI | GitHub Actions (`macos-15`/`macos-26` runners) | Build, test, lint, and release pipeline. |
| Distribution | **GitHub Releases only** (zip + DMG), signed with a stable self-signed certificate. Sparkle handles in-app updates. | No App Store (the sandbox forbids the accessibility APIs anyway) and no paid Apple Developer account needed. See §7.1. |

**Local prerequisite:** the Command Line Tools (Swift 6) are enough to build, test, bundle and run. They include the macOS 26 SDK, so Liquid Glass compiles. With only the Command Line Tools, `make test` adds the Swift Testing framework path that SwiftPM doesn't find on its own. Xcode 26+ (free) is optional, for debugging and Instruments profiling.

---

## 3. Architecture

```
┌──────────────────────────────────────────────────────────────────────┐
│ SaladApp (menu bar agent, LSUIElement)                               │
│  AppCoordinator ── ModeController (state machine: idle/label/search/ │
│                    scroll/grid/palette/missionControl)               │
├──────────────┬──────────────┬───────────────┬───────────────┬────────┤
│ SaladInput   │ SaladAX      │ SaladOverlay  │ SaladActions  │SaladUI │
│ event tap,   │ element      │ per-screen    │ click/press,  │Settings│
│ hotkeys,     │ discovery,   │ panels, label │ scroll, drag, │Onboard │
│ hyper key,   │ web predicate│ layers, theme │ hover, focus  │Stats   │
│ layouts,     │ search, app  │ renderer      │               │        │
│ secure input │ quirks, cache│               │               │        │
├──────────────┼──────────────┼───────────────┼───────────────┼────────┤
│ SaladHints   │ SaladSearch  │ SaladVision   │ SaladSpaces   │SaladKit│
│ label gen,   │ fuzzy match, │ SCK capture,  │ Mission Ctrl, │settings│
│ stable labels│ ranking      │ OCR + CoreML  │ instant switch│storage,│
│              │              │               │               │logging │
└──────────────┴──────────────┴───────────────┴───────────────┴────────┘
```

### 3.1 Repository layout

```
salad/
├── Package.swift                # all modules, the app target and tests
├── Makefile                     # build / test / app / run / lint / format / cert
├── App/                         # SaladApp target (entry, coordinator, menu bar)
├── Sources/
│   ├── SaladKit/                # Settings model, persistence, logging, utils
│   ├── SaladInput/              # EventTap, HotkeyMatcher, HyperKey, KeyboardLayout, SecureInput
│   ├── SaladAX/                 # AXElement wrapper, TreeWalker, WebPredicateQuery, AppQuirks, Warmup
│   ├── SaladHints/              # LabelGenerator, StableLabelStore
│   ├── SaladSearch/             # FuzzyMatcher, Ranker
│   ├── SaladOverlay/            # OverlayPanel, LabelLayer, ScrollBorderLayer, Themes
│   ├── SaladActions/            # Clicker, Scroller, Dragger, CursorRestore
│   ├── SaladVision/             # ScreenCapture, OCRDetector, UIDetector (CoreML), Merger
│   ├── SaladSpaces/             # MissionControl, InstantSpaceSwitch
│   ├── SaladMenus/              # Menu command palette (X2)
│   └── SaladUI/                 # SwiftUI Settings, Onboarding, Stats, Inspector
├── Resources/                   # Assets, sounds (original), quirks.json, Localizable.xcstrings
├── Tests/                       # Unit tests per module
├── TestBench/                   # Fixture app with known controls for integration tests
├── Scripts/                     # release.sh, sign.sh, appcast.sh
├── .github/workflows/           # ci.yml, release.yml
└── docs/                        # User guide, CONTRIBUTING, app-compat matrix
```

### 3.2 Mode state machine

```
idle ──hotkey──▶ label ──type label──▶ act ──chain?──▶ label
  │                │ ⇧/search key         │ no
  │                ▼                      ▼
  ├──hotkey──▶ search ──Return──▶ act ──▶ idle
  ├──hotkey──▶ scroll ──Esc──▶ idle
  ├──hotkey──▶ grid / palette
  └──MC opened (auto)──▶ missionControl
Any mode: Esc → idle;  same hotkey again → idle (toggle)
```

`ModeController` is a `@MainActor` class. Each mode is a `Mode` protocol object (`activate()`, `handle(key:) -> KeyDisposition`, `deactivate()`), so new modes (grid, palette) plug in cleanly.

---

## 4. Subsystem designs

### 4.1 Permissions (SaladKit/Permissions)
- **Accessibility** (required): `AXIsProcessTrustedWithOptions(prompt:)`. Poll every 1 s during onboarding until granted. Deep-link to `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`.
- **Screen Recording** (optional, Vision only): `CGPreflightScreenCaptureAccess` / `CGRequestScreenCaptureAccess`.
- **Input Monitoring**: covered by Accessibility for a `kCGSessionEventTap` that modifies events. Detect failure to create the tap and guide the user.
- **Signing and TCC:** TCC grants are tied to the code signature's *designated requirement*. Ad-hoc signing changes the requirement on every build, so users would have to re-grant Accessibility after **every update**. Debug and release builds are therefore signed with one long-lived self-signed "Salad Code Signing" certificate (§7.1), which keeps the designated requirement stable across builds and releases. The designated requirement is pinned explicitly in the build settings.
- **Re-grant detection:** if the app is trusted but the event tap fails to create (stale TCC entry after a signature change), onboarding tells the user to remove and re-add Salad in Privacy & Security → Accessibility.

### 4.2 Input (SaladInput)
- **Three input paths, each with one job:**
  1. **Chord hotkeys → `RegisterEventHotKey`** (Carbon). These still fire while Secure Input is on, when a `CGEventTap` receives nothing, so Salad can be activated even with a password field focused.
  2. **Key tap** (active filter): `CGEvent.tapCreate(.cgSessionEventTap, .headInsertEventTap, .defaultTap, mask: keyDown|keyUp|flagsChanged)` on a dedicated thread with its own run loop. It handles modifier-only shortcuts, the Hyper key, and keys **while a mode is active**, which are forwarded to `ModeController` through a lock-free queue and **swallowed**. The callback must be cheap.
  3. **Mouse watcher tap** (`.listenOnly`, separate tap): `leftMouseDown | rightMouseDown | otherMouseDown | scrollWheel`. It only cancels a pending modifier-only tap. Listen-only means it can never add latency to or block a click. `mouseMoved` is deliberately excluded because of its event rate.
- **Auto re-enable**: on `.tapDisabledByTimeout` / `.tapDisabledByUserInput`, re-enable immediately and log it. Nothing slow (AX calls!) ever runs inside a tap callback. This is what keeps slow Chromium AX calls from getting the tap disabled.
- **KeyUp bookkeeping**: when a keyDown is swallowed, record its keycode and swallow the matching keyUp. Never swallow a keyUp whose keyDown was passed through. This prevents a "stuck Space" after a `⇧⌘Space` activation from breaking Space shortcuts in other apps.
- **HotkeyMatcher**: supports chords (registered via path 1), **modifier-only** shortcuts (press and release a modifier within 400 ms, with left/right distinguished via device-dependent flag bits), and double-tap modifiers. A modifier-only shortcut is cancelled if *any* key, any other modifier, any mouse button, or any scroll happens between press and release. Otherwise "tap Right ⌘" would fire on every quick ⌘-click and ⌘-scroll. Activation hotkeys toggle.
- **HyperKey**: map Caps Lock → F18 with `hidutil property --set '{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0x700000039,"HIDKeyboardModifierMappingDst":0x70000006D}]}'` (user-level, no root).
  - **Before remapping**, clear the Caps Lock lock state with `IOHIDSetModifierLockState(kIOHIDCapsLockState, false)`. Otherwise a user who had Caps Lock on is stuck in ALL CAPS with no key to turn it off.
  - In the key tap, F18 down/up toggles hyper state, and ⌃⌥⇧⌘ flags are added to **both keyDown and the matching keyUp** of every key pressed while hyper is held.
  - Optional "tap alone sends Esc". Reapply at launch and wake; restore the original mapping on quit or disable. Preserve any existing user mappings (read, merge, write).
  - **Limitation:** Hyper chords don't work during Secure Input, because the flags are added by the tap. The menu bar warning says so.
- **KeyboardLayout**: `TISCopyCurrentKeyboardLayoutInputSource` + `UCKeyTranslate` build a keycode↔character table, which is rebuilt on `kTISNotifySelectedKeyboardInputSourceChanged`. Labels are defined as characters and resolved through the table, so Dvorak/AZERTY users type what they see. There's an option for "physical positions" (labels follow QWERTY key positions regardless of layout). Characters that the current layout can't type unmodified are dropped from the alphabet.
- **Label matching is by keycode, not by the produced character.** Each keypress is translated with `UCKeyTranslate` using *no* modifiers, so `Shift`+key in search mode matches the same label as the bare key on every layout.
- **SecureInput**: check `IsSecureEventInputEnabled()` on activation. If it's on, the key tap won't see keys, so the overlay panel becomes key temporarily (activating `NSPanel`) and reads keys via `NSEvent` local monitor. Focus is handed back to the previous app when the mode ends. The menu bar icon shows a warning naming the responsible process (`ioreg -l -w 0 | grep kCGSSessionSecureInputPID` → `NSRunningApplication`).

### 4.3 Element discovery (SaladAX)
- **Scope**: by default, the frontmost app's focused window, plus its menu bar when open menus are present, plus open sheets/popovers. Optional: all on-screen windows (X8), Dock, menu extras (`SystemUIServer`, `ControlCenter`), and Notification Center. Visible windows are found with `CGWindowListCopyWindowInfo(.optionOnScreenOnly)`, and occluded regions are subtracted so we don't label hidden controls.
- **Occlusion filtering**: before subtracting, drop from the window list:
  - **Salad's own windows** (own PID). Otherwise the full-screen overlay panels "cover" the whole screen and every element is dropped.
  - Windows with `kCGWindowAlpha == 0`.
  - Windows with `kCGWindowLayer != 0`, except known system overlays that do occlude, such as the menu bar and Notification Center.
  - Windows with zero size, and shadow or helper windows.
- **AX window ↔ CGWindowID**: the public AX API doesn't expose a window's `CGWindowID`. Use the undocumented but widely used `_AXUIElementGetWindow` (resolved with `dlsym` at runtime, so a missing symbol degrades gracefully). Fall back to PID + frame + title matching. This mapping is needed for occlusion, Mission Control app badges, and vision capture.
- **AXElement wrapper**: a `Sendable` struct around `AXUIElement` with batched attribute fetch via `AXUIElementCopyMultipleAttributeValues` for `[role, subrole, position, size, title, description, value, help, identifier, enabled, actions-ish, children]`. Batch fetch is ~5–10× faster than one call per attribute.
- **Threading**: AX calls are blocking IPC. They **never** run on Swift's cooperative thread pool, because blocked pool threads starve the rest of the app. They run on a dedicated, bounded `AXWorkerPool`: one serial `Thread`/`DispatchQueue` per target PID, with a cap of about 6 PIDs in parallel. A target app answers AX requests on its own main thread, one at a time, so fanning out concurrent requests to the same PID gains nothing and can stall it. Results are bridged back to async code with continuations.
- **Timeouts**: `AXUIElementSetMessagingTimeout(app, 0.15)` for ordinary attribute reads, so a hung app can't freeze Salad. The whole-tree `AXUIElementsForSearchPredicate` call gets a longer per-call timeout (about 1 s) because big web pages legitimately take longer.
- **Exhaustive walker**: BFS on the PID's worker. Different windows of *different* apps (all-windows mode) are walked in parallel across workers. Prune any subtree whose frame doesn't intersect the visible clip rect (window ∩ nearest scroll area ∩ screen). Use `AXVisibleChildren`/`AXVisibleRows`/`AXVisibleColumns` for tables, outlines, and collections so we never walk 10 k off-screen rows. Depth cap 60, node cap 8 k.
- **Fast query (web + modern apps)**: the parameterized attribute `AXUIElementsForSearchPredicate` (supported by WebKit and Chromium) with search keys `AXAnyTypeSearchKey` filtered to links, buttons, controls, text fields, and so on, plus `AXVisibleOnly = true` and `AXResultsLimit`. This returns every match in one IPC round trip, which is the key to instant browser labels. Fall back to the walker where unsupported.
- **Actionable heuristic**: roles `AXButton, AXLink, AXCheckBox, AXRadioButton, AXPopUpButton, AXMenuButton, AXMenuItem, AXMenuBarItem, AXTextField, AXTextArea, AXSearchField, AXComboBox, AXSlider, AXIncrementor, AXDisclosureTriangle, AXTab, AXDockItem, AXCell/AXRow (selectable)`. Also any element whose actions include `AXPress`, `AXShowMenu`, `AXOpen`, `AXConfirm`, or `AXPick`, and web elements with `AXPress` or a click listener (`AXIsClickable`-ish via subrole). Excluded: disabled, zero-size, and fully clipped elements.
- **De-duplication**: when a parent and child have ≥ 85 % IoU frames, keep the most specific actionable element (prefer the one with `AXPress`, then the deeper one). Collapse link wrappers around images.
- **Chromium/Electron enablement**: set `AXManualAccessibility = true` on the app element (Electron and modern Chromium). Only set `AXEnhancedUserInterface = true` when necessary, because it breaks window animations and interferes with window managers. Detect embedded browser engines by looking in `Contents/Frameworks/` for `Electron Framework.framework` (VS Code, Slack, Discord, Notion, Obsidian) **or** `Chromium Embedded Framework.framework` (Spotify, Steam, and others). The decision is recorded per bundle ID in `quirks.json`.
- **Warm-up ("instant tree")**: on `NSWorkspace.didActivateApplicationNotification`, set `AXManualAccessibility = true` **once per PID** (tracked in a set, cleared on app termination). Chromium builds its accessibility tree in the background after that, so the first hotkey press is fast.
- **No element cache.** Every activation queries fresh. A cached tree risks clicking a stale position after scrolling or layout changes, and the fast predicate query makes caching unnecessary.
- **App quirks** (`quirks.json`, X12): per bundle ID, e.g. `{"com.tinyspeck.slackmacgap": {"manualAccessibility": true, "detection": "fast", "clickMethod": "mouse"}}`. It ships with entries for Notion, Superhuman, Slack, Discord, VS Code, Obsidian, Spotify, and Chromium-family browsers.

### 4.4 Labels (SaladHints)
- **Alphabet**: default starts with the keys under resting fingers, **letters only**: `f j d k s l a g h r u e i w o q p t y v m c n x b z`. Punctuation is excluded for two reasons: `;` is the "show everything" key in search mode, and punctuation moves around or needs Shift on many layouts. User editable, validated against the current layout, and the validator rejects `*`, `;`, and other reserved mode keys.
- **Generation**: prefix-free codes of minimal length. For N elements and alphabet size k, compute the smallest code length L such that combinations cover N, mixing L−1 and L lengths so the shortest codes are used as much as possible (the standard hint algorithm). Assign the shortest/most ergonomic codes to elements nearest the mouse cursor / focused element, or to the most likely targets (buttons > links > cells).
- **Typing**: each typed char narrows the visible labels, and non-matching labels fade out. When exactly one label matches fully, act immediately (in label mode) or move focus to it (in search mode with Shift). `Backspace` undoes the last char.
- **Stable labels (F14)**: an element *signature* = `bundleID + windowRole/title-pattern + AX role path (role[index] chain, trimmed) + identifier/title/description`. When an element is clicked, its label is persisted to `~/Library/Application Support/Salad/stable-labels.json` (or SQLite if it gets large). On activation, stable labels are reserved first, then the generator fills in the rest while avoiding prefix conflicts with reserved codes.
  - **Automatically assigned stable labels are always 2+ characters.** A 1-character stable label would permanently take that letter away as a prefix and make dense screens need longer labels everywhere. Users can still assign a 1-character label by hand in Settings, and the editor warns about the cost.
  - Stable labels not used for 30 days expire (configurable). Settings → Labels lists them by app, editable and deletable, with conflict detection.

### 4.5 Search (SaladSearch)
- A searchable string per element combines title, description, value (short), help, placeholder, identifier, and role description.
- Normalise: lowercase, strip spaces, fold diacritics (`folding(options: [.caseInsensitive, .diacriticInsensitive])`).
- Fuzzy scoring in the style of fzf: contiguous-match bonus, word-boundary bonus, prefix bonus, and a gap penalty. Ties break by on-screen proximity to the cursor, then by size.
- `*` or `;` → everything. Results re-rank on every keystroke in < 8 ms for 5 k elements (precomputed normalised strings, SIMD-friendly byte arrays).
- UI: a small floating search pill near the focused window (or the cursor's screen), the match count, and a green focus ring on the current target.

### 4.6 Overlay (SaladOverlay)
- One `NSPanel` per `NSScreen`: borderless, transparent, `.nonactivatingPanel` (never steals focus), `ignoresMouseEvents = true`, `level = .screenSaver`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`. Panels are kept alive and hidden between activations, which avoids window creation cost.
- Rendering: Core Animation layers, one `CALayer` per label with a pre-rasterised text layer (glyph cache per theme). Animations are disabled inside a `CATransaction`. Hundreds of labels must render in < 16 ms.
- Coordinates: AX gives global top-left-origin points relative to the primary screen. A rect `(x, y, w, h)` converts to Cocoa bottom-left as `NSRect(x: x, y: primaryHeight − (y + h), width: w, height: h)`, where `primaryHeight = NSScreen.screens.first?.frame.height`. Using `y` instead of `y + h` would shift every box up by its own height. Then convert to each panel's local space and respect each screen's `backingScaleFactor`.
  - Guard `NSScreen.screens` being empty or changing during display reconfiguration: listen for `didChangeScreenParametersNotification`, rebuild panels, and abort an in-flight activation.
  - All conversion lives in one `CoordinateSpace` type with unit tests over fake multi-screen arrangements, including screens above, left of, and below the primary screen.
- Placement: a label anchors at the element's top-left (configurable: centre, left-middle). Collision avoidance nudges overlapping labels (greedy, ≤ 2 px steps) and keeps them inside the screen.
- Themes (F15): Dark, Light, Classic (yellow), High-contrast, and Colour-blind-safe, plus rounding, size (S/M/L/XL), font (SF Mono default), opacity, and shadow. **Liquid Glass**: `NSGlassEffectView` on macOS 26+ is used **only for the few large surfaces**: the search pill, menu palette, inspector, and Settings preview. Label badges always stay plain `CALayer`s, because hundreds of glass views would blow the render budget. The "Glass" label theme imitates the look with cheap layer styling (translucent fill, hairline border, soft shadow). Live preview in Settings.
- Scroll border: a blue 3 px rounded border around the active scroll area, with number badges `0–9` on the others.

### 4.7 Actions (SaladActions)
- **Click method resolution** (per quirk/profile): (1) `AXPress` when available and the element isn't a web text field (fast, no cursor movement). (2) A synthetic mouse event at the element's best click point: the centre, or for multi-line links the centre of the first line rect via `AXBoundsForRange`.
- Synthetic events: `CGEvent(mouseEventSource:mouseType:...)` posted to `.cghidEventTap`. Double click sets `kCGMouseEventClickState = 2` on the second pair. Right click uses `AXShowMenu` or right-mouse events. ⌘-click and ⌥-click set flags on the events.
- **`AXPress` never blocks the mode flow.** `AXPress` on pop-up buttons and menu-opening controls often doesn't return until the menu closes, because the target runs a nested menu loop. The press is sent on the PID's AX worker without waiting for it. Salad dismisses its overlay immediately, and the click chain is driven by AX notifications (§ click chain below), never by the press returning.
- **Cursor restore**: optionally restore the cursor to its original position after a synthetic click (default on), and hide the cursor during the move. Wait about 40 ms after the synthetic `mouseUp` before warping back, because some apps read the cursor location after the event arrives.
- **Text inputs**: focus via `AXFocused = true` + click, end any chain, and leave Salad idle so the user can type.
- **Hover (X4)**: warp the cursor (`CGWarpMouseCursorPosition`) + post `mouseMoved`.
- **Drag (X4)**: mouse down at source → incremental `leftMouseDragged` events → mouse up at the target label.
- **Click chain (F6)**: after the action is *dispatched* (not completed), wait for the UI to settle, then re-run discovery and re-show labels. Settling means an `AXObserver` notification (`kAXMenuOpened`, `kAXCreated`, `kAXLayoutChanged`, `kAXFocusedUIElementChanged`) followed by 50 ms of quiet, or 250 ms at most. Stop on: a text input target, Esc, the focus leaving the app, or an empty result.
- **Sounds (F19)**: short original sounds (made for Salad, CC0) through `NSSound`/AVAudioPlayer. Volume follows the system alert volume and can be toggled.

### 4.8 Scroll mode (SaladActions/Scroller)
- Discover `AXScrollArea` elements (and web scroll containers via the predicate search) in the focused window, sorted by area (largest first) and then by proximity to the cursor. Number them `0–9`.
- Scrolling: macOS delivers scroll-wheel events to whatever is under the **actual cursor**, not the event's `location` field. So **warping the cursor is required**, not a fallback. On entering scroll mode, or when switching areas, Salad hides the cursor and warps it to the active area's centre. It restores both on exit. Then it posts `CGEvent(scrollWheelEvent2Source:units: .pixel ...)` at the HID tap.
- **Clear modifier flags on synthetic scroll events.** `Shift` + vertical wheel means horizontal scroll in AppKit and many apps, so with Shift held for dash, `j`/`k` would scroll sideways. Every synthetic scroll event gets `flags = []`, and its event source uses `.privateState` so the physical Shift isn't merged in. Phase 3 verifies this in AppKit, Safari, Chrome, and Electron. If an app still reads the global Shift state, dash falls back to a different modifier for that app (set in `quirks.json`).
- **Smooth, held-key scrolling**: on keyDown we start a `CADisplayLink` loop (`NSScreen.displayLink`, macOS 14+) that emits small pixel deltas with ease-in acceleration until keyUp. Key auto-repeat is ignored. `Shift` = dash multiplier. Scroll speed and dash speed are independent sliders, and dash may be slower than normal.
- `d`/`u`: animate half the area's height. `gg`/`G`: set the vertical `AXScrollBar`'s `AXValue` to 0/1 when available, else a large animated scroll. A pending-`g` timeout of 500 ms.
- `h/j/k/l` keycodes are resolved via KeyboardLayout, so Dvorak users get the same characters, or the same physical keys if they prefer that option.

### 4.9 Mission Control (SaladSpaces/MissionControl)
- **Detecting Mission Control**: opening it does *not* make the Dock the frontmost app, because the previous app stays frontmost. So detection never relies on `frontmostApplication`. Instead:
  1. An `AXObserver` on the Dock's application element subscribes to its Mission Control/Exposé notifications (`AXExposeShowAllWindows`, `AXExposeShowFrontWindows`, `AXExposeShowDesktop`, `AXExposeExit`). These notification names are undocumented, so each one is verified per macOS version.
  2. As a cross-check and fallback, `CGWindowListCopyWindowInfo` is checked for Dock-owned full-screen windows at Mission Control's window layer. This is polled at 10 Hz only after a likely trigger: F3, `⌃↑`, a four-finger swipe up, or a hot corner.
- Read the window thumbnail elements from the Dock's AX tree, label them, and act via `AXPress`. Map each thumbnail to its owning app via title/frame matching with `CGWindowListCopyWindowInfo`, and badge it with `NSRunningApplication.icon`.
- "Auto-activate in Mission Control" toggle (Settings → Clicking).
- This is the most OS-version-fragile area, so isolate it behind a `MissionControlAdapter` protocol with per-OS-version implementations (26, 27…), and add a TestBench smoke script per release.

### 4.10 Instant space switching (SaladSpaces/InstantSpaceSwitch) — *experimental, opt-in*
- Intercept `⌃←`/`⌃→` (and optionally `⌃1…9`) in the event tap, and synthesise a Dock-swipe gesture event pair with extreme velocity so the Dock completes the switch with no visible slide animation. This is the technique used by existing open-source tools. It relies on undocumented CGEvent gesture fields.
- Trackpad: gestures arrive as the undocumented event type `29` (NSEventTypeGesture) at 60–120 Hz. They're handled on a **separate, dedicated tap and thread**, created only when this feature is on, so any hiccup in it can never stall keyboard handling and keyboard work can never make the trackpad stutter. The callback does constant-time work only.
- Keyboard: `⌃←`/`⌃→` are also macOS symbolic hotkeys, and the Dock may act on them before or alongside a session tap. Salad swallows them in the tap and verifies there's no double switch. If one happens on a given macOS version, the user is told to turn off the system shortcut in Keyboard Shortcuts → Mission Control while the feature is enabled.
- No SIP changes, no Dock injection, no private frameworks loaded. If the technique stops working on a new macOS, detect it (the space didn't change within 200 ms) and fall back to passing the key through untouched.

### 4.11 Vision detection (SaladVision) — *opt-in, macOS 14+*
- **Capture**: `SCScreenshotManager.captureImage` of the focused window only (needs Screen Recording permission). Cache results by window ID + a cheap content hash.
  - `SCShareableContent` enumeration alone costs 50–150 ms, so it **never runs on the hotkey path**. A background `ShareableContentCache` refreshes it on app activation, window create/destroy, and Space change. The hotkey path looks up the `SCWindow` by `CGWindowID` (§4.3) and captures immediately, refreshing only on a cache miss.
- **Detectors**, run in parallel:
  1. **OCR (always on when Vision is enabled, no download)**: `VNRecognizeTextRequest` (`.fast` level) → text boxes become clickable candidates that are also searchable by their text.
  2. **UI element detector (optional download)**: finds icon-only buttons, checkboxes, toggles, toolbar icons, and canvas controls, which OCR can't see.
- **The v1 detector is OmniParser v2.0 `icon_detect`** (`microsoft/OmniParser-v2.0` on Hugging Face):
  - YOLO-family, AGPL-3.0, 40.6 MB at FP32 and about 20 MB after FP16 Core ML conversion.
  - GPL-3.0 §13 explicitly allows combining with AGPL-3.0 work. The model ships as a separate, opt-in download with its own `LICENSE` file and a link to its source.
  - **Not chosen for v1:** `icon_detect_v3` (YOLOv9-E, MIT). It's 281 MB at FP32 and about 70 MB even at INT8, and probably over the latency budget. Benchmark a quantized version later. Switch only if it's clearly more accurate *and* within budget, which would also remove the AGPL question.
- **Safe conversion pipeline (`salad-vision` repo, CI only)**:
  - The upstream weights are Python pickles (`model.pt`), and Hugging Face flags `icon_detect_v3` as suspicious. Loading a pickle can run arbitrary code, so they are **never loaded in Salad or casually on a dev machine**.
  - One isolated, network-restricted CI container downloads them at a pinned commit hash, verifies the hash, and converts with `coremltools`.
  - The output graph is checked (expected ops and shapes only), and only the resulting `.mlpackage` is published as a GitHub release asset with a SHA-256 checksum. Salad verifies the checksum before installing it.
- **Export settings** (chosen by benchmark on real macOS screenshots, not defaults):
  - **Input resolution and aspect ratio:** desktop windows are wide and toolbar icons are 16–24 pt. Squashing a wide window into the default 640×640 square shrinks icons to about 4–5 px and ruins recall. Compare 640 vs. 1024/1280 square and a rectangular 16:10 input (e.g. 1280×800). Always **letterbox** (pad), never stretch. Very large windows may be tiled into 2 overlapping crops if that beats one downscaled pass.
  - **`nms=False` at export:** non-maximum suppression runs in Swift (a simple class-aware NMS over a few hundred boxes, well under 1 ms). This keeps the whole Core ML graph on the Neural Engine instead of falling back to the CPU for the NMS op.
  - Precision FP16 by default. INT8 only if the benchmark shows no recall loss.
  - The benchmark set is about 200 labelled screenshots of AX-blind apps, with recall/precision and latency recorded per export variant in the repo.
- **Download on demand**: Settings → Vision → "Download detector (≈ 20 MB)". It's verified and stored in Application Support, and can be removed. OCR works without it.
- **Merge** (`VisionMerger`), using two different overlap measures for two different jobs:
  1. **Dedup against AX (IoU):** drop any detector or OCR box with IoU > 0.4 against an AX element, since AX already covers it.
  2. **Attach text to detector boxes (containment / IoA):** for each OCR text box, compute `intersection / textBox.area`. If it's ≥ 0.6, the text goes inside that detector box, so the box becomes searchable by that text and the text box is dropped as a separate candidate. IoU can't work here: a 200×36 button with a 24×16 "OK" inside has an IoU of only about 0.05. When text sits inside several boxes, the smallest containing box wins.
  3. **Dedup detector boxes among themselves:** Swift NMS (above).
  4. Remaining OCR-only text becomes its own clickable candidate.
  - Everything left becomes a `VisionElement`, clicked via synthetic mouse events at the box centre. Vision runs only for the focused window, and only when enabled per app or globally.
- **Budget:** ≤ 120 ms on Apple Silicon for capture + detector + OCR + merge. Labels from AX render first, and vision labels stream in when ready.
- **Long term:** fine-tune on openly licensed UI screenshot datasets plus synthetic macOS screenshots generated from TestBench and SwiftUI/AppKit control galleries.

### 4.12 Menu command palette (SaladMenus, X2)
- Walk `AXMenuBar` → `AXMenuBarItem` → `AXMenu` → `AXMenuItem` on the app's AX worker. Show full paths ("File › Export › PDF…") and shortcuts, fuzzy-search with SaladSearch, and `AXPress` the leaf. Disabled items are hidden.
- **Don't freeze the target app.** Reading a menu's children can make the app build huge dynamic menus on its main thread, blocking it for seconds. Examples: Safari Bookmarks/History, Finder Recent Folders, Xcode Schemes, Services, and Open Recent. Limits:
  - Recursion depth ≤ 4, and ≤ 100 children per submenu.
  - A wall-clock budget of about 300 ms per app per indexing pass. Results are partial if the budget runs out.
  - A `dynamicMenus` deny-list in `quirks.json` (plus a generic rule for "Services", "Open Recent", "History", "Bookmarks"). These submenus are only expanded on demand, when the user's query path enters them.
  - Each app's index is cached until the app posts `kAXMenuOpened` or changes its focused window. Indexing happens on app activation, in the background, so the palette opens instantly.

### 4.13 Grid mode (X3)
- Full-screen 3×3 grid (keys `q w e / a s d / z x c` or the layout equivalent). Each keypress zooms into a cell, and after 3–4 levels it reaches pixel precision. `Space` clicks, `⇧Space` right clicks, and `Return` double clicks.

### 4.14 Settings & persistence (SaladKit + SaladUI)
- `AppSettings`: a `Codable` struct, versioned with migrations. **Single source of truth: `~/.config/salad/config.json`** (X6). `UserDefaults` is not used for settings, so the two can never disagree. Only machine-local state that shouldn't sync goes in `UserDefaults`, such as window positions and the onboarding-done flag.
  - Writes are atomic (temp file + rename), debounced by 300 ms, and pretty-printed with sorted keys, so the file diffs well in dotfiles.
  - **Live reload watches the parent directory** (`~/.config/salad/`) with a `DispatchSource` vnode/FSEvents watcher, not the file itself. Editors save atomically, which replaces the file's inode and silently kills a file-level watcher.
  - **No feedback loop:** after each write, Salad remembers the SHA-256 of what it wrote and ignores change events whose content hash matches. External edits are validated. On a parse error, the last good settings stay in effect and a notification shows the line and column.
- Settings window (SwiftUI, sidebar):
  - **General**: launch at login, menu bar icon style, sounds, updates.
  - **Shortcuts**: recorder for each mode (label, search, scroll, grid, palette, inspector), Hyper key, toggle behaviour.
  - **Clicking**: label alphabet, Fast/Exhaustive, click chain, auto-click on unique search match, restore cursor, label position, all-windows mode, Mission Control auto-activate.
  - **Scrolling**: speed, dash speed, smoothness, `hjkl` vs. physical keys.
  - **Appearance**: themes, size, rounding, Liquid Glass, opacity, font, live preview.
  - **Labels**: stable label editor.
  - **Apps**: ignored apps, per-app profiles (X5).
  - **Vision**: enable, permission, model download.
  - **Spaces**: instant switching toggle.
  - **Stats** (opt-in).
  - **Advanced**: import/export config, quirks overrides, AX Inspector, logs, reset.
  - **About**: version, changelog (from the Sparkle appcast release notes), links, credits.
- **Default shortcuts must not hijack common app shortcuts.** For example, `⇧⌘/` is Help → Search, `⇧⌘G` is Find Previous and Go to Folder, `⇧⌘P` is Page Setup and the editor command palette, and `⇧⌘J` is Chrome Downloads.
  - **Bound out of the box:** label mode `⇧⌘Space` only. It's not a system shortcut and rarely used by apps.
  - **Hyper-key set (recommended, offered in onboarding).** Hyper chords collide with nothing:

    | Mode | Shortcut |
    |---|---|
    | Label | `Hyper+F` |
    | Search | `Hyper+S` |
    | Scroll | `Hyper+J` |
    | Menu palette | `Hyper+P` |
    | Grid | `Hyper+G` |
    | Inspector | `Hyper+I` |

  - **Without Hyper**, the other modes start unbound and onboarding asks the user to pick.
  - **Conflict checker** in the shortcut recorder warns when a combination is:
    - a macOS symbolic hotkey (read from `com.apple.symbolichotkeys`),
    - used by a running app's menu (`AXMenuItemCmdChar`/`AXMenuItemCmdModifiers`, via the SaladMenus index),
    - or on a built-in list of popular-app shortcuts (Chrome, VS Code, Xcode, Slack, Finder).

### 4.15 Onboarding (F21)
1. Welcome.
2. Accessibility permission (live status).
3. Choose shortcuts (with a Hyper key offer).
4. Practice playground: a window full of buttons, links, a list, and a scroll view. The user completes three tasks: label-click, search-click, scroll.
5. Optional features: Vision, instant Spaces, stats.
6. Done, with a cheat sheet.

### 4.16 Stats (F22)
- Opt-in, local only (`stats.sqlite`): counts by mode, by app, and by day. Time saved = clicks × configurable seconds-per-mouse-trip (default 1.5 s). Swift Charts views. One-click reset.

### 4.17 Logging & diagnostics
- `os.Logger` subsystems per module, with signposts around discovery/render for Instruments.
- "Copy diagnostics" button: OS version, app version, settings (sanitised), last 200 log lines, and AX timings. No window titles unless the user opts in.

---

## 5. Implementation phases & milestones

Each phase ends with a tagged pre-release and written acceptance criteria.

### Phase 0 — Foundations (week 1)
- Toolchain: Command Line Tools (Swift 6). Xcode optional.
- `git init`, LICENSE, README, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, issue templates, `Package.swift`, Makefile, bundle script, and module skeletons.
- CI: build + `swift test` + lint on every PR.
- Menu bar agent app (`LSUIElement`) with a quit item, and the Permissions module + basic onboarding step 2.
- Create the self-signed "Salad Code Signing" certificate, back it up offline, and use it for local debug builds from day one.
- ✅ *Done when:* CI is green, the app launches as a menu bar item, and the Accessibility grant is detected live.

### Phase 1 — Label mode MVP (weeks 2–3)
- EventTap with swallow/keyUp bookkeeping and auto re-enable. A hard-coded hotkey.
- AXElement wrapper with batched fetch and the exhaustive walker for native apps.
- LabelGenerator, single-screen overlay, and typing to narrow.
- Clicker (AXPress + synthetic left click), `Esc`, toggle.
- ✅ *Done when:* labels render in Finder/Notes/System Settings in ≤ 100 ms, typing a label clicks the right element, and there's no stuck key after activation.

### Phase 2 — Search mode + full action set (weeks 4–5)
- FuzzyMatcher/Ranker, search pill UI, focus navigation (`Tab`/`↓`/`⌃N`, `⇧Tab`/`↑`/`⌃P`), and Shift+label jump.
- Double click, right click, ⌘-click, hover, focus-only, cursor restore.
- Inspector `?`.
- ✅ *Done when:* the search/keys tables in §1.1 all work, with unit tests for the matcher and label generator.

### Phase 3 — Scroll mode (week 6)
- Scroll area discovery, blue border, number badges, smooth held-key scrolling, dash, `d`/`u`/`gg`/`G`, and area cycling.
- ✅ *Done when:* it works in Safari, Chrome, Finder lists, Xcode editor, and Notes, with no focus stealing.

### Phase 4 — Browsers & Electron (weeks 7–8)
- `AXManualAccessibility` enablement, the predicate fast query, warm-up cache, `AXObserver` invalidation, `quirks.json`, and Fast/Exhaustive settings.
- ✅ *Done when:* Chrome/Arc/Brave/Edge/Safari/Firefox, VS Code, Slack, Discord, Notion, Obsidian, Spotify, and Superhuman all label accurately. Chromium labels in ≤ 150 ms warm, and the tap is never disabled across a 30-minute soak test.

### Phase 5 — Settings, input polish, multi-monitor (weeks 9–10)
- The SwiftUI Settings window (all panes except Vision, Spaces, and Stats), shortcut recorder, modifier-only shortcuts, Hyper key, keyboard layouts, Secure Input fallback, ignored apps, themes + Liquid Glass, sounds, menu bar menu + status states, launch at login, multi-screen overlays, and the config file.
- ✅ *Done when:* every setting persists and applies live, it works under Dvorak/AZERTY/Colemak, and it works on 2–3 mixed-DPI displays.

### Phase 6 — Click chain, stable labels, onboarding, stats (weeks 11–12)
- ✅ *Done when:* chain stops on text inputs, stable labels survive relaunch and are editable, the onboarding playground is complete, and stats are opt-in.

### Phase 7 — Mission Control & instant Spaces (weeks 13–14)
- ✅ *Done when:* Mission Control thumbnails are labelled with app icons and auto-activate works on macOS 26 (and the 27 betas). Instant switching works with fallback detection.

### Phase 8 — Vision (weeks 15–18, parallel workstream)
- 8a: ScreenCaptureKit capture cache + OCR candidates + `VisionMerger` (IoU dedup against AX, containment text attach). Ships first.
- 8b: The `salad-vision` repo: isolated conversion CI for `icon_detect`, a benchmark set, a resolution/aspect sweep, `nms=False` export + Swift NMS, and the download/verify flow.
- ✅ *Done when:* a curated set of "AX-blind" apps (canvas UIs, games launchers, some Electron toolbars) gets usable labels, in ≤ 120 ms.

### Phase 9 — Extras (weeks 19–21)
- Menu command palette, grid mode, drag, per-app profiles, all-windows/window labels, automation (URL scheme, App Intents, CLI), AX Inspector, localisation scaffold.

### Phase 10 — 1.0 release (week 22)
- Self-signed release signing in CI, zip + DMG, Sparkle appcast, checksums + attestations, install guide (Gatekeeper steps), docs site (GitHub Pages), app-compat matrix, and the announcement.
- ✅ *Done when:* a clean Mac can install 1.0 from the Releases page following the README alone, and a Sparkle update from 1.0 to 1.0.1 keeps Accessibility access.

---

## 6. Testing strategy
- **Unit tests** (`swift test`, no permissions needed): LabelGenerator (prefix-free, minimal length, stable reservations), FuzzyMatcher scoring, KeyboardLayout mapping (fixture layouts), coordinate conversion across fake screen arrangements, HotkeyMatcher (modifier-only timing, keyUp bookkeeping), settings migrations, and the IoU merge.
- **TestBench app**: a fixture app with known AppKit + SwiftUI + WKWebView controls, nested scroll views, a table with 10 k rows, popovers, and sheets. Integration tests (XCUITest-hosted or a small harness) assert that discovery finds exactly the expected element set and timings.
- **Compatibility matrix**: a manual checklist per release across the §4.3 apps, macOS 14/15/26/27, and Intel + Apple Silicon. Results are published in `docs/compat.md`.
- **Performance tests**: signpost-based benchmarks in CI (TestBench) that fail on > 20 % regressions.
- **Soak test**: a script that activates/dismisses 1,000× across apps, checking for leaks (Instruments) and tap disables.

## 7. CI/CD
- `ci.yml`: on PR and pushes to main — `make lint` → `make build` → `make test` → `make app`. The debug `.app` is uploaded as a workflow artifact.
- `release.yml`: on tag `v*`, in order:
  1. Release build.
  2. Import the self-signed certificate (`.p12` + password from repo secrets) into a temporary keychain.
  3. `codesign --deep --force --timestamp=none` everything with it, inner frameworks first.
  4. Verify the designated requirement matches the pinned one.
  5. Zip (`ditto -c -k --keepParent`) + DMG.
  6. Sparkle EdDSA-sign.
  7. Update `appcast.xml` on `gh-pages`.
  8. Publish the GitHub Release with notes and SHA-256 checksums.
  9. Generate a build-provenance attestation (`actions/attest-build-provenance`).

### 7.1 Distribution: GitHub Releases, no App Store, no notarization
Salad ships only as downloads on the GitHub Releases page, for technical users who install it themselves. That removes the App Store and the $99/yr Apple Developer Program from the plan, but four things still need deliberate design:

1. **A stable signing identity (most important).** Accessibility permission is bound to the code signature. With ad-hoc signing (`codesign -s -`), *every update* looks like a new app to macOS, so users silently lose Accessibility access and must remove and re-add Salad after each update.
   - Create one long-lived **self-signed code-signing certificate** (Keychain Access → Certificate Assistant → "Code Signing" type, 10-year validity).
   - Sign every build with it and pin the designated requirement (`certificate leaf = H"<sha1>"`) so permissions persist across updates.
   - Store the `.p12` as a GitHub Actions secret **and** back it up offline. Losing it forces every user to re-grant permissions once.
2. **Gatekeeper on first launch.** Un-notarized downloads are quarantined. On macOS 15+ the old Control-click → Open bypass is gone. The README and release notes document both options, with screenshots:
   - Try to open the app → System Settings → Privacy & Security → **Open Anyway**, or
   - run `xattr -dr com.apple.quarantine /Applications/Salad.app`.
3. **Updates.** Sparkle 2's EdDSA signatures don't depend on Apple signing. Sparkle also checks that an update's code signature matches the installed app's, which the stable certificate satisfies. The appcast is hosted on GitHub Pages and points at release assets. Phase 10 must verify that a Sparkle-installed update launches without a new Gatekeeper prompt and keeps Accessibility access.
4. **Hardened Runtime is off.** It's only required for notarization, and library validation can refuse to load embedded frameworks (Sparkle) signed by a self-signed identity with no Team ID. Revisit if notarizing later.

Trust signals for an unsigned-by-Apple app:
- Reproducible build instructions, so anyone can build from source with `make release`.
- SHA-256 checksums and GitHub build-provenance attestations (`gh attestation verify Salad.zip --repo AriaTofighi/salad`).
- A short security note explaining exactly why Salad needs Accessibility (and, for Vision, Screen Recording).

Optional later:
- A personal Homebrew tap (`AriaTofighi/homebrew-salad`). The official `homebrew/cask` repo requires apps that pass Gatekeeper, so check Homebrew's current policy for un-notarized casks in third-party taps first.
- If a Developer ID is ever bought, notarization is one added CI step and removes all first-launch friction. Migrating would change the designated requirement once, and users would re-grant Accessibility once.

## 8. Security & privacy
- No entitlements beyond what's needed (Hardened Runtime is off for now, see §7.1). No network beyond Sparkle and the model download (both toggleable).
- Never log typed keys outside active modes. Never read the values of secure text fields (skip `AXSecureTextField`).
- Restore the Caps Lock mapping and any `AXEnhancedUserInterface` changes on quit or crash (track them in a recovery file checked at next launch).

## 9. Performance budgets

| Path | Budget (p50 / p95, Apple Silicon) |
|---|---|
| Hotkey → labels visible (native) | 60 ms / 100 ms |
| Hotkey → labels visible (Chromium, warm) | 90 ms / 150 ms |
| Keystroke → overlay update | 4 ms / 8 ms |
| Search re-rank, 5 k elements | 3 ms / 8 ms |
| Vision pass (focused window) | 80 ms / 120 ms |
| Idle CPU / memory | ~0 % / < 60 MB |

## 10. Risks & mitigations

| Risk | Mitigation |
|---|---|
| macOS updates break Mission Control / space switching | Adapter-per-OS-version, beta testing every WWDC, graceful fallback |
| Chromium AX flakiness / slowness | Messaging timeouts, never doing AX work in the tap callback, warm cache, `AXManualAccessibility` over `AXEnhancedUserInterface` |
| Secure Input blocks the tap | Activating-panel fallback + clear UI explanation |
| TCC permission resets on rebuilds and updates | One self-signed certificate for all builds, pinned designated requirement, offline backup of the key (§7.1) |
| First-launch Gatekeeper friction (not notarized) | Clear README steps for Open Anyway / `xattr`, checksums, provenance attestations, build-from-source path |
| Bundled model weights' license conflicts with Salad's license | License review before choosing a detector (§4.11) |
| A synthetic event or AX call blocks Salad's input path | Three separate input paths, AX only on per-PID workers, listen-only mouse tap |
| Vision model quality | Ship OCR first, benchmark export settings on real screenshots, keep it opt-in |
| Malicious or tampered upstream model weights (pickles) | Conversion only in isolated CI at a pinned hash, graph check, checksummed `.mlpackage` only |
| Undocumented gesture fields (instant Spaces) | Opt-in, experimental label, auto-detect failure |

## 11. Documentation
- `docs/user-guide.md`: every mode, key table, and setting.
- `docs/compat.md`: the app matrix.
- `docs/architecture.md`: this plan, distilled.
- `docs/contributing-quirks.md`: how to add an app quirk.
- In-app cheat sheet (`?` from the menu bar).

## 12. Definition of done for 1.0
All of F1–F26 and X1, X2, X3, X5, X6, X11, X12 are shipped and tested against the compat matrix. Performance budgets are met. Releases are signed with the stable certificate and auto-update while keeping permissions, and the docs are published.

## 13. Open decisions
1. **Default shortcuts**: confirm the §4.14 approach (only `⇧⌘Space` bound by default, plus the Hyper set).

Settled:
- License GPL-3.0-or-later (§0).
- Vision: OCR always on, plus OmniParser `icon_detect` converted to Core ML as the optional download (§4.11).
- Minimum macOS 14.
- GitHub Releases only, self-signed, no notarization (§7.1).
