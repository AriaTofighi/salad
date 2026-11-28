// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladKit

/// Sound effects (PLAN.md F19): a soft click when Salad clicks, and a short warning when a key
/// does nothing or a mode can't start. Both follow the user's settings.
@MainActor
final class Feedback {
    var settings = AppSettings.Sounds()

    private lazy var clickSound: NSSound? = Self.sound("Tink", volume: 0.25)
    private lazy var warningSound: NSSound? = Self.sound("Funk", volume: 0.35)

    func click() {
        guard settings.clicks else { return }
        play(clickSound)
    }

    func warning() {
        guard settings.warnings else { return }
        play(warningSound) ?? NSSound.beep()
    }

    @discardableResult
    private func play(_ sound: NSSound?) -> Void? {
        guard let sound else { return nil }
        sound.stop()
        sound.play()
        return ()
    }

    private static func sound(_ name: String, volume: Float) -> NSSound? {
        let sound = NSSound(named: NSSound.Name(name))
        sound?.volume = volume
        return sound
    }
}
