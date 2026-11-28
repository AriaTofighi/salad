// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladInput
import SaladKit

/// Reads keys for a mode while Secure Input is on (PLAN.md §4.2, "SecureInput").
///
/// Secure Input (a focused password field, some terminals) hides keystrokes from event taps.
/// The activation shortcut still arrives (Carbon hotkeys work through it), so Salad briefly
/// becomes the active app with an invisible key window and reads keys with a local event
/// monitor instead. When the mode ends, the previous app is made active again.
@MainActor
final class SecureInputCapture {
    private var monitor: Any?
    private var window: NSPanel?
    private var previousApp: NSRunningApplication?
    private let onKey: (KeyInput) -> Void

    init(onKey: @escaping (KeyInput) -> Void) {
        self.onKey = onKey
    }

    var isActive: Bool { monitor != nil }

    func begin(returningTo app: NSRunningApplication?) {
        guard monitor == nil else { return }
        previousApp = app

        let panel = KeyCatcherPanel(
            contentRect: CGRect(x: 0, y: 0, width: 1, height: 1), styleMask: [.borderless], backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.alphaValue = 0.01
        panel.level = .screenSaver
        window = panel

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            let key = KeyInput(
                keyCode: CGKeyCode(event.keyCode), flags: CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)),
                isRepeat: event.isARepeat, isDown: event.type == .keyDown)
            self?.onKey(key)
            return nil  // Salad's invisible window has no use for it
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        Log.modes.info("Secure Input is on: reading keys through Salad's own window")
    }

    /// Stops reading keys and gives focus back to the app the mode worked on.
    func end() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        window?.orderOut(nil)
        window = nil
        previousApp?.activate()
        previousApp = nil
    }
}

/// A borderless panel that can still become the key window.
private final class KeyCatcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
