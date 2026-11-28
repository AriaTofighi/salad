// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Decides which key events the tap swallows (PLAN.md §4.2, "KeyUp bookkeeping").
///
/// While capturing, every keyDown is swallowed and its key code remembered. A keyUp is
/// swallowed only if its keyDown was. That rule holds even after capturing stops, so a key
/// held across the end of a mode never delivers a lone keyUp (or a lone keyDown) to an app,
/// which is what leaves keys "stuck" in other apps.
public struct SwallowState: Sendable {
    public var isCapturing = false
    public private(set) var swallowedDowns: Set<CGKeyCode> = []

    /// One key that is captured even while idle, until a deadline (uptime nanoseconds).
    /// Used for "press Return again to double-click" right after a mode has ended.
    public private(set) var armed: (keyCode: CGKeyCode, deadline: UInt64)?

    public init() {}

    /// Records a keyDown the tap swallowed for its own reasons (a matched shortcut), so its
    /// repeats and its keyUp are swallowed too.
    public mutating func markSwallowed(_ keyCode: CGKeyCode) {
        swallowedDowns.insert(keyCode)
    }

    public mutating func arm(keyCode: CGKeyCode, until deadline: UInt64) {
        armed = (keyCode, deadline)
    }

    public mutating func disarm() {
        armed = nil
    }

    /// - Parameter now: Uptime in nanoseconds, compared against an armed key's deadline.
    /// - Returns: `true` if the event must be swallowed.
    public mutating func shouldSwallow(keyCode: CGKeyCode, isDown: Bool, now: UInt64 = 0) -> Bool {
        // Auto-repeat of a key whose press was swallowed (e.g. a held shortcut) is swallowed too.
        if isDown, swallowedDowns.contains(keyCode) { return true }
        if isDown {
            if !isCapturing, let armed {
                // Any key press ends the armed window; only the armed key is captured.
                self.armed = nil
                guard armed.keyCode == keyCode, now < armed.deadline else { return false }
                swallowedDowns.insert(keyCode)
                return true
            }
            guard isCapturing else { return false }
            swallowedDowns.insert(keyCode)
            return true
        }
        return swallowedDowns.remove(keyCode) != nil
    }
}
