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

    /// The unmodified, lowercased character for a key, if it types a single printable one.
    public func character(for keyCode: CGKeyCode) -> Character? {
        characters[keyCode]
    }

    public func rebuild() {
        guard let layout = Self.currentLayoutData() else {
            Log.input.warning("No Unicode keyboard layout data; falling back to US QWERTY")
            characters = Self.usQWERTY
            return
        }
        var table: [CGKeyCode: Character] = [:]
        layout.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            let keyboardLayout = base.assumingMemoryBound(to: UCKeyboardLayout.self)
            for code in Self.typingKeyCodes {
                var deadKeys: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    keyboardLayout, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                    OptionBits(1 << kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
                guard status == noErr, length == 1,
                    let char = String(utf16CodeUnits: chars, count: length).lowercased().first,
                    !char.isWhitespace, !char.isNewline
                else { continue }
                table[code] = char
            }
        }
        characters = table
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
