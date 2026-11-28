// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

// Salad is a menu bar agent: no Dock icon, no main window (LSUIElement in Info.plist).
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
