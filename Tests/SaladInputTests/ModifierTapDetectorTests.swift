// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import SaladKit
import Testing

@testable import SaladInput

@Suite("ModifierTapDetector")
struct ModifierTapDetectorTests {
    let ms: UInt64 = 1_000_000
    let rightCommandDown = CGEventFlags(
        rawValue: CGEventFlags.maskCommand.rawValue | ModifierKey.rightCommand.deviceFlag)
    let up = CGEventFlags(rawValue: 0x100)

    func detector(double: Bool = false) -> ModifierTapDetector {
        var detector = ModifierTapDetector()
        detector.targets = [.init(id: 7, key: .rightCommand, double: double)]
        return detector
    }

    @Test("a quick press and release fires")
    func tap() {
        var d = detector()
        let down = d.flagsChanged(keyCode: 54, flags: rightCommandDown, now: 0)
        let release = d.flagsChanged(keyCode: 54, flags: up, now: 120 * ms)
        #expect(down == nil)
        #expect(release?.id == 7)
    }

    @Test("holding too long doesn't fire")
    func tooLong() {
        var d = detector()
        _ = d.flagsChanged(keyCode: 54, flags: rightCommandDown, now: 0)
        let release = d.flagsChanged(keyCode: 54, flags: up, now: 600 * ms)
        #expect(release == nil)
    }

    @Test("a key, click or scroll in between cancels (⌘-click must not fire)")
    func cancelled() {
        var d = detector()
        _ = d.flagsChanged(keyCode: 54, flags: rightCommandDown, now: 0)
        d.cancel()  // e.g. the mouse watcher saw a click
        let release = d.flagsChanged(keyCode: 54, flags: up, now: 100 * ms)
        #expect(release == nil)
    }

    @Test("the other side's key doesn't count")
    func otherSide() {
        var d = detector()
        let leftDown = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | ModifierKey.leftCommand.deviceFlag)
        _ = d.flagsChanged(keyCode: 55, flags: leftDown, now: 0)
        let release = d.flagsChanged(keyCode: 55, flags: up, now: 100 * ms)
        #expect(release == nil)
    }

    @Test("pressed together with another modifier doesn't count")
    func withOtherModifier() {
        var d = detector()
        let both = CGEventFlags(rawValue: rightCommandDown.rawValue | CGEventFlags.maskShift.rawValue)
        _ = d.flagsChanged(keyCode: 54, flags: both, now: 0)
        let release = d.flagsChanged(keyCode: 54, flags: up, now: 100 * ms)
        #expect(release == nil)
    }

    @Test("a double tap needs two taps close together")
    func doubleTap() {
        var d = detector(double: true)
        _ = d.flagsChanged(keyCode: 54, flags: rightCommandDown, now: 0)
        let first = d.flagsChanged(keyCode: 54, flags: up, now: 80 * ms)
        _ = d.flagsChanged(keyCode: 54, flags: rightCommandDown, now: 200 * ms)
        let second = d.flagsChanged(keyCode: 54, flags: up, now: 280 * ms)
        #expect(first == nil)
        #expect(second?.id == 7)
    }

    @Test("two taps too far apart are not a double tap")
    func doubleTooSlow() {
        var d = detector(double: true)
        _ = d.flagsChanged(keyCode: 54, flags: rightCommandDown, now: 0)
        _ = d.flagsChanged(keyCode: 54, flags: up, now: 80 * ms)
        _ = d.flagsChanged(keyCode: 54, flags: rightCommandDown, now: 900 * ms)
        let second = d.flagsChanged(keyCode: 54, flags: up, now: 980 * ms)
        #expect(second == nil)
    }
}
