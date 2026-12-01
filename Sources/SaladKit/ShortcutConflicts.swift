// SPDX-License-Identifier: GPL-3.0-or-later

import CoreFoundation
import Foundation

/// Warns when a shortcut is already used by macOS or by popular apps (PLAN.md §4.14,
/// "Conflict checker").
public enum ShortcutConflicts {
    /// Shortcuts that many apps rely on, which Salad would take over everywhere.
    static let wellKnown: [(keyCode: UInt16, modifiers: ModifierSet, use: String)] = [
        (49, [.command], "Spotlight"),
        (49, [.control], "switching input sources"),
        (49, [.control, .option], "switching input sources"),
        (49, [.option, .command], "Finder's search window"),
        (49, [.control, .command], "the Emoji & Symbols viewer"),
        (44, [.shift, .command], "Help menu search"),
        (5, [.shift, .command], "Find Previous, and Go to Folder in Finder"),
        (35, [.shift, .command], "Page Setup, and the command palette in code editors"),
        (38, [.shift, .command], "Downloads in Chrome"),
        (48, [.command], "switching apps"),
        (12, [.command], "quitting apps"),
        (13, [.command], "closing windows"),
    ]

    /// From macOS 27, ⇧⌘Space asks Siri about the front window (Visual Intelligence) when
    /// Siri AI is on. That shortcut isn't in the symbolic hot key preferences, so it's listed here.
    public static var siriUsesShiftCommandSpace: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }

    /// A sentence describing what else uses `shortcut`, or `nil` if nothing known does.
    public static func conflict(for shortcut: Shortcut) -> String? {
        let keyCode: UInt16
        let modifiers: ModifierSet
        switch shortcut {
        case .modifierTap(let key, let double):
            guard double, key.modifier == .command else { return nil }
            return "Siri also opens on a ⌘ double-tap, if its shortcut is set to that."
        case .chord(let code, let mods):
            (keyCode, modifiers) = (code, mods)
        }
        if keyCode == 49, modifiers == [.shift, .command], siriUsesShiftCommandSpace {
            return "Also used for Siri's Visual Intelligence when Siri AI is on."
        }
        if let known = wellKnown.first(where: { $0.keyCode == keyCode && $0.modifiers == modifiers }) {
            return "Also used for \(known.use)."
        }
        if systemShortcuts().contains(where: { $0.keyCode == keyCode && $0.modifiers == modifiers }) {
            return "Also a macOS shortcut (System Settings → Keyboard → Keyboard Shortcuts)."
        }
        return nil
    }

    /// Enabled macOS shortcuts, from the user's symbolic hot key preferences.
    static func systemShortcuts() -> [(keyCode: UInt16, modifiers: ModifierSet)] {
        guard
            let all = CFPreferencesCopyAppValue(
                "AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString)
                as? [String: [String: Any]]
        else { return [] }
        return all.values.compactMap { entry in
            guard entry["enabled"] as? Bool == true,
                let value = entry["value"] as? [String: Any],
                let parameters = value["parameters"] as? [Int], parameters.count == 3,
                parameters[1] >= 0, parameters[1] < 0xFFFF
            else { return nil }
            return (UInt16(parameters[1]), modifiers(fromEventFlags: parameters[2]))
        }
    }

    /// These preferences store modifiers as `NSEvent.ModifierFlags` bits.
    static func modifiers(fromEventFlags flags: Int) -> ModifierSet {
        var set = ModifierSet()
        if flags & (1 << 17) != 0 { set.insert(.shift) }
        if flags & (1 << 18) != 0 { set.insert(.control) }
        if flags & (1 << 19) != 0 { set.insert(.option) }
        if flags & (1 << 20) != 0 { set.insert(.command) }
        return set
    }
}
