// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import SaladKit

/// Recognises modifier-only shortcuts: tapping a modifier on its own, once or twice
/// (PLAN.md §4.2, "HotkeyMatcher").
///
/// A tap is a press and release of one modifier key within `maxTapDuration`, with nothing
/// else in between: no other key, no other modifier, no click and no scroll. Otherwise
/// "tap Right ⌘" would fire on every quick ⌘-click or ⌘-scroll. Pure logic, fed by the tap.
public struct ModifierTapDetector: Sendable {
    public struct Target: Sendable, Equatable {
        public let id: Int
        public let key: ModifierKey
        public let double: Bool

        public init(id: Int, key: ModifierKey, double: Bool) {
            self.id = id
            self.key = key
            self.double = double
        }
    }

    public var targets: [Target] = []
    public var maxTapDuration: UInt64 = 400_000_000  // ns
    public var doubleTapWindow: UInt64 = 350_000_000  // ns

    private var pressed: (key: ModifierKey, at: UInt64)?
    private var lastTap: (key: ModifierKey, at: UInt64)?

    public init() {}

    /// Feed every `flagsChanged` event. Returns the shortcut that fired, if any.
    public mutating func flagsChanged(keyCode: CGKeyCode, flags: CGEventFlags, now: UInt64) -> Target? {
        guard let key = ModifierKey(keyCode: keyCode) else {
            cancel()  // Caps Lock, Fn and friends interrupt a tap too
            return nil
        }
        let isDown = flags.rawValue & key.deviceFlag != 0
        let held = ModifierSet(cgFlags: flags)

        if isDown {
            // Only a modifier pressed on its own can start a tap.
            pressed = held == key.modifier ? (key, now) : nil
            return nil
        }

        guard let start = pressed, start.key == key else { return nil }
        pressed = nil
        guard now - start.at <= maxTapDuration else {
            lastTap = nil
            return nil
        }

        if let single = targets.first(where: { $0.key == key && !$0.double }) {
            lastTap = nil
            return single
        }
        if let double = targets.first(where: { $0.key == key && $0.double }) {
            if let last = lastTap, last.key == key, now - last.at <= doubleTapWindow {
                lastTap = nil
                return double
            }
            lastTap = (key, now)
        }
        return nil
    }

    /// Something other than a modifier happened (a key, a click, a scroll): no tap.
    public mutating func cancel() {
        pressed = nil
        lastTap = nil
    }
}
