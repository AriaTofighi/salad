// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// The four shortcut modifiers. Stored in settings as names, e.g. `["command", "shift"]`.
public struct ModifierSet: OptionSet, Hashable, Sendable, Codable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let control = ModifierSet(rawValue: 1 << 0)
    public static let option = ModifierSet(rawValue: 1 << 1)
    public static let shift = ModifierSet(rawValue: 1 << 2)
    public static let command = ModifierSet(rawValue: 1 << 3)
    /// All four at once, which the Hyper key sends (PLAN.md F17).
    public static let hyper: ModifierSet = [.control, .option, .shift, .command]

    private static let names: [(ModifierSet, String)] = [
        (.control, "control"), (.option, "option"), (.shift, "shift"), (.command, "command"),
    ]

    public init(cgFlags: CGEventFlags) {
        var set = ModifierSet()
        if cgFlags.contains(.maskControl) { set.insert(.control) }
        if cgFlags.contains(.maskAlternate) { set.insert(.option) }
        if cgFlags.contains(.maskShift) { set.insert(.shift) }
        if cgFlags.contains(.maskCommand) { set.insert(.command) }
        self = set
    }

    public var cgFlags: CGEventFlags {
        var flags = CGEventFlags()
        if contains(.control) { flags.insert(.maskControl) }
        if contains(.option) { flags.insert(.maskAlternate) }
        if contains(.shift) { flags.insert(.maskShift) }
        if contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    /// Carbon modifier bits, for `RegisterEventHotKey`.
    public var carbon: UInt32 {
        var bits: UInt32 = 0
        if contains(.command) { bits |= 1 << 8 }  // cmdKey
        if contains(.shift) { bits |= 1 << 9 }  // shiftKey
        if contains(.option) { bits |= 1 << 11 }  // optionKey
        if contains(.control) { bits |= 1 << 12 }  // controlKey
        return bits
    }

    /// In Apple's standard order: ⌃⌥⇧⌘.
    public var symbols: String {
        if self == .hyper { return "Hyper " }
        return [(ModifierSet.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            .filter { contains($0.0) }.map(\.1).joined()
    }

    public init(from decoder: Decoder) throws {
        let names = try decoder.singleValueContainer().decode([String].self)
        var set = ModifierSet()
        for name in names {
            if let match = Self.names.first(where: { $0.1 == name }) { set.insert(match.0) }
        }
        self = set
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.names.filter { contains($0.0) }.map(\.1))
    }
}

/// A modifier key on one side of the keyboard, for modifier-only shortcuts (PLAN.md F16).
public enum ModifierKey: String, Codable, Sendable, CaseIterable {
    case leftCommand, rightCommand, leftShift, rightShift, leftOption, rightOption, leftControl, rightControl

    public var keyCode: CGKeyCode {
        switch self {
        case .leftCommand: 55
        case .rightCommand: 54
        case .leftShift: 56
        case .rightShift: 60
        case .leftOption: 58
        case .rightOption: 61
        case .leftControl: 59
        case .rightControl: 62
        }
    }

    public init?(keyCode: CGKeyCode) {
        guard let key = Self.allCases.first(where: { $0.keyCode == keyCode }) else { return nil }
        self = key
    }

    public var modifier: ModifierSet {
        switch self {
        case .leftCommand, .rightCommand: .command
        case .leftShift, .rightShift: .shift
        case .leftOption, .rightOption: .option
        case .leftControl, .rightControl: .control
        }
    }

    /// The device-dependent bit macOS sets in event flags while this exact key is down.
    public var deviceFlag: UInt64 {
        switch self {
        case .leftControl: 0x0000_0001
        case .leftShift: 0x0000_0002
        case .rightShift: 0x0000_0004
        case .leftCommand: 0x0000_0008
        case .rightCommand: 0x0000_0010
        case .leftOption: 0x0000_0020
        case .rightOption: 0x0000_0040
        case .rightControl: 0x0000_2000
        }
    }

    public var displayName: String {
        let side = rawValue.hasPrefix("left") ? "Left" : "Right"
        return "\(side) \(modifier.symbols)"
    }
}

/// A shortcut Salad listens for.
public enum Shortcut: Hashable, Sendable, Codable {
    /// A key with modifiers, like ⇧⌘Space.
    case chord(keyCode: UInt16, modifiers: ModifierSet)
    /// Tapping a modifier on its own (twice, if `double`), like tapping Right ⌘.
    case modifierTap(key: ModifierKey, double: Bool)

    /// ⇧⌘Space: the default label-mode shortcut (PLAN.md §4.14).
    public static let shiftCommandSpace = Shortcut.chord(keyCode: 49, modifiers: [.shift, .command])

    /// - Parameter keyName: Names a key code using the current keyboard layout.
    public func displayName(keyName: (UInt16) -> String) -> String {
        switch self {
        case .chord(let keyCode, let modifiers):
            return modifiers.symbols + keyName(keyCode)
        case .modifierTap(let key, let double):
            return double ? "\(key.displayName) double-tap" : "\(key.displayName) tap"
        }
    }
}

/// Names of keys that don't type a character.
public enum KeyNames {
    public static let special: [UInt16: String] = [
        36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Esc", 76: "Enter", 117: "⌦", 115: "Home",
        119: "End", 116: "Page Up", 121: "Page Down", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
        109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17",
        79: "F18", 80: "F19", 90: "F20",
    ]
}
