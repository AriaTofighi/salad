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

    public init() {}

    /// - Returns: `true` if the event must be swallowed.
    public mutating func shouldSwallow(keyCode: CGKeyCode, isDown: Bool) -> Bool {
        if isDown {
            guard isCapturing else { return false }
            swallowedDowns.insert(keyCode)
            return true
        }
        return swallowedDowns.remove(keyCode) != nil
    }
}
