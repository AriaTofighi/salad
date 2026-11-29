// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladInput
import SaladKit
import SaladSpaces

/// Handles ⌃← / ⌃→ when instant Space switching is on (PLAN.md §4.10).
///
/// After each switch it checks the result against the window server's list of desktops:
/// - nothing changed (the technique stopped working on this macOS): the original keystroke is
///   sent on to macOS, so the system shortcut still works;
/// - it went the wrong way: the direction is corrected, remembered, and fixed up at once.
@MainActor
final class SpaceSwitchController {
    private static let flippedKey = "instantSpaceSwitchDirectionFlipped"
    private var flipped = UserDefaults.standard.bool(forKey: SpaceSwitchController.flippedKey)
    private var busy = false

    func handle(toRight: Bool) {
        guard InstantSpaceSwitch.isSupported else { return sendOriginalKey(toRight: toRight) }
        guard !busy else { return }
        let before = SpaceInfo.current()
        // At the first or last desktop there's nowhere to go; macOS would only bounce.
        if let before, toRight ? before.index >= before.count - 1 : before.index <= 0 { return }

        busy = true
        InstantSpaceSwitch.post(toRight: toRight != flipped)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300)) { [weak self] in
            self?.check(before: before, toRight: toRight)
        }
    }

    private func check(before: SpaceInfo.Position?, toRight: Bool) {
        defer { busy = false }
        guard let before, let after = SpaceInfo.current() else { return }
        if after.index == before.index {
            Log.modes.notice("Instant Space switch had no effect; sending the keystroke on to macOS")
            return sendOriginalKey(toRight: toRight)
        }
        guard (after.index > before.index) != toRight else { return }
        // Went the wrong way: remember the right direction and go back two steps' worth.
        flipped.toggle()
        UserDefaults.standard.set(flipped, forKey: Self.flippedKey)
        Log.modes.notice("Instant Space switch direction corrected")
        InstantSpaceSwitch.post(toRight: toRight != flipped)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [flipped] in
            InstantSpaceSwitch.post(toRight: toRight != flipped)
        }
    }

    /// Posts ⌃← / ⌃→ marked as Salad's own, so the key tap lets it through to macOS.
    private func sendOriginalKey(toRight: Bool) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: toRight ? 124 : 123, keyDown: down)
            else { continue }
            event.flags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
            event.setIntegerValueField(.eventSourceUserData, value: KeyTap.syntheticMarker)
            event.post(tap: .cghidEventTap)
        }
    }
}
