# App compatibility

How well Salad works in each app, per release. **Please add to this** through the [App compatibility issue form](https://github.com/AriaTofighi/salad/issues/new?template=app_compatibility.yml), attaching a screenshot from Settings → Advanced → Accessibility Inspector when something's missing.

Legend: ✅ works well · 🟡 works with gaps (see notes) · ❌ doesn't work · ❔ not tested yet

| App | Labels | Search | Scroll | Notes |
|---|---|---|---|---|
| Finder | ✅ | ✅ | ✅ | |
| System Settings | ✅ | ✅ | ✅ | Sidebar rows searchable by their text |
| Safari | ✅ | ✅ | ✅ | Web pages through the fast query |
| Google Chrome | ✅ | ✅ | ✅ | Page content appears a moment after Chrome first starts |
| Chrome web apps (PWAs) | ✅ | ✅ | ✅ | |
| Visual Studio Code | ✅ | ✅ | ✅ | Electron |
| Mission Control | ✅ | — | — | Windows and desktops, with app icons |
| Arc, Brave, Edge, Vivaldi | ❔ | ❔ | ❔ | Chromium: expected to work like Chrome |
| Firefox | ❔ | ❔ | ❔ | Quirk entry unverified |
| Slack, Discord, Notion, Obsidian, Superhuman | ❔ | ❔ | ❔ | Electron; quirk entries unverified |
| Spotify | ❔ | ❔ | ❔ | CEF |

Tested on macOS 26.6, Apple Silicon. Per-app fixes live in [`Resources/quirks.json`](../Resources/quirks.json); see [CONTRIBUTING.md](../CONTRIBUTING.md).
