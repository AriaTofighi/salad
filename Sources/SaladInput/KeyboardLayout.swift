// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox
import CoreGraphics
import Foundation
import SaladKit

/// Maps key codes to the characters the current keyboard layout types (PLAN.md §4.2).
///
/// Labels are matched by key code, translated with **no modifiers**, so Dvorak, AZERTY and
/// Colemak users type the letters they see, and Shift+key matches the same label as the
/// bare key. Rebuilt whenever the input source changes.
@MainActor
public final class KeyboardLayout {
    public private(set) var characters: [CGKeyCode: Character] = [:]
    /// What each key types with Shift held, e.g. `*` and `?` on US layouts.
    public private(set) var shiftedCharacters: [CGKeyCode: Character] = [:]
    private var observer: NSObjectProtocol?

    public init() {
        rebuild()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
    }

    /// Match letters by their US QWERTY position instead of what the layout types, for people
    /// who learned labels by finger position (PLAN.md §4.2).
    public var matchPhysicalKeys = false

    /// The unmodified, lowercased character for a key, if it types a single printable one.
    public func character(for keyCode: CGKeyCode) -> Character? {
        if matchPhysicalKeys, let physical = Self.usQWERTY[keyCode] { return physical }
        return characters[keyCode]
    }

    /// A short name for a key, for showing shortcuts: its character, or a name like "Space".
    public func displayName(for keyCode: UInt16) -> String {
        if let name = KeyNames.special[keyCode] { return name }
        if let character = characters[CGKeyCode(keyCode)] { return String(character).uppercased() }
        return "Key \(keyCode)"
    }

    /// The character a key types with Shift held, if it's a single printable one.
    public func shiftedCharacter(for keyCode: CGKeyCode) -> Character? {
        shiftedCharacters[keyCode]
    }

    public func rebuild() {
        guard let layout = Self.currentLayoutData() else {
            Log.input.warning("No Unicode keyboard layout data; falling back to US QWERTY")
            characters = Self.usQWERTY
            shiftedCharacters = [:]
            return
        }
        characters = Self.translate(layout, modifierState: 0, lowercase: true)
        // UCKeyTranslate takes Carbon modifier bits shifted right by 8.
        shiftedCharacters = Self.translate(layout, modifierState: UInt32((shiftKey >> 8) & 0xFF), lowercase: false)
    }

    private static func translate(_ layout: Data, modifierState: UInt32, lowercase: Bool) -> [CGKeyCode: Character] {
        var table: [CGKeyCode: Character] = [:]
        layout.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            let keyboardLayout = base.assumingMemoryBound(to: UCKeyboardLayout.self)
            for code in typingKeyCodes {
                var deadKeys: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    keyboardLayout, UInt16(code), UInt16(kUCKeyActionDown), modifierState, UInt32(LMGetKbdType()),
                    OptionBits(1 << kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
                guard status == noErr, length == 1 else { continue }
                let string = String(utf16CodeUnits: chars, count: length)
                guard let char = (lowercase ? string.lowercased() : string).first,
                    !char.isWhitespace, !char.isNewline
                else { continue }
                table[code] = char
            }
        }
        return table
    }

    private static func currentLayoutData() -> Data? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue()
        return data as Data
    }

    /// The main typing block (letters, digits, punctuation): key codes 0–50 minus
    /// Return (36), Tab (48) and Space (49). Keypad keys are left out.
    private static let typingKeyCodes: [CGKeyCode] = (0...50).map { CGKeyCode($0) }
        .filter { ![KeyCode.returnKey, KeyCode.tab, KeyCode.space].contains($0) }

    private static let usQWERTY: [CGKeyCode: Character] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b",
        12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 31: "o", 32: "u", 34: "i", 35: "p",
        37: "l", 38: "j", 40: "k", 45: "n", 46: "m",
    ]
}
