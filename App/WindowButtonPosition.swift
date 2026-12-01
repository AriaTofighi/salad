// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Moves a window's close, minimize and zoom buttons so their centers sit a set distance from the
/// window's top, to line up with content drawn in a title bar taller than the window's own (as
/// System Settings does).
///
/// AppKit lays the buttons out again on resize, focus and full-screen changes, so this moves
/// them back whenever their frame changes. In full screen they stay where AppKit puts them.
@MainActor
final class WindowButtonPosition: NSObject {
    private let window: NSWindow
    private let centerFromTop: CGFloat
    /// The y each button was last moved to, to tell AppKit's layouts apart from ours.
    private var applied: [NSWindow.ButtonType: CGFloat] = [:]

    private static let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

    init(window: NSWindow, centerFromTop: CGFloat) {
        self.window = window
        self.centerFromTop = centerFromTop
        super.init()
        for type in Self.types {
            guard let button = window.standardWindowButton(type) else { continue }
            button.postsFrameChangedNotifications = true
            // Selector-based, so the observation ends when this object goes away.
            NotificationCenter.default.addObserver(
                self, selector: #selector(buttonMoved), name: NSView.frameDidChangeNotification, object: button)
            apply(type)
        }
    }

    @objc private func buttonMoved(_ notification: Notification) {
        for type in Self.types where window.standardWindowButton(type) === notification.object as? NSView {
            apply(type)
        }
    }

    private func apply(_ type: NSWindow.ButtonType) {
        guard let button = window.standardWindowButton(type), !window.styleMask.contains(.fullScreen) else {
            return
        }
        let y = button.frame.origin.y
        guard y != applied[type] else { return }  // our own move
        // Window coordinates start at the bottom left, title bar included.
        let center = window.frame.height - button.convert(button.bounds, to: nil).midY
        let down = (centerFromTop - center).rounded()
        let moved = y + (button.superview?.isFlipped == true ? down : -down)
        applied[type] = moved
        button.setFrameOrigin(CGPoint(x: button.frame.origin.x, y: moved))
    }
}
