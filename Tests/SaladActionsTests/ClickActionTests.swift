// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import SaladActions

@Suite("ClickAction")
struct ClickActionTests {
    @Test(
        "modifiers on the confirming key pick the action",
        arguments: [
            (CGEventFlags(), ClickAction.click),
            (.maskShift, .rightClick),
            (.maskCommand, .commandClick),
            (.maskAlternate, .hover),
            (.maskControl, .focus),
        ])
    func mapping(flags: CGEventFlags, expected: ClickAction) {
        #expect(ClickAction.forConfirm(modifiers: flags) == expected)
    }

    @Test("caps lock and device bits don't change the action")
    func ignoresOtherFlags() {
        #expect(ClickAction.forConfirm(modifiers: [.maskAlphaShift, .maskNonCoalesced]) == .click)
        #expect(ClickAction.forConfirm(modifiers: [.maskShift, .maskAlphaShift]) == .rightClick)
    }

    @Test("combined modifiers fall back to a plain click")
    func combined() {
        #expect(ClickAction.forConfirm(modifiers: [.maskShift, .maskCommand]) == .click)
    }
}
