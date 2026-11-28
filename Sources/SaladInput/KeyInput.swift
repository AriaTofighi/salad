// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// A key press captured while a Salad mode is active.
public struct KeyInput: Sendable, Equatable {
    public let keyCode: CGKeyCode
    public let flags: CGEventFlags
    public let isRepeat: Bool
    /// `false` for a key release. Only scroll mode cares: it scrolls while a key is held.
    public let isDown: Bool

    public init(keyCode: CGKeyCode, flags: CGEventFlags, isRepeat: Bool, isDown: Bool = true) {
        self.keyCode = keyCode
        self.flags = flags
        self.isRepeat = isRepeat
        self.isDown = isDown
    }

    /// Only the modifiers that matter for shortcuts (no caps lock, no device bits).
    public var modifiers: CGEventFlags {
        flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate])
    }
}

/// Virtual key codes for keys that mean the same thing on every layout.
/// Letter keys are never matched by code: see `KeyboardLayout`.
public enum KeyCode {
    public static let returnKey: CGKeyCode = 36
    public static let tab: CGKeyCode = 48
    public static let space: CGKeyCode = 49
    public static let delete: CGKeyCode = 51
    public static let escape: CGKeyCode = 53
    public static let keypadEnter: CGKeyCode = 76
    public static let downArrow: CGKeyCode = 125
    public static let upArrow: CGKeyCode = 126
}
