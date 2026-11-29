// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import SaladKit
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
            (CGEventFlags([.maskAlternate, .maskShift]), .drag),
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

@Suite("ScrollPhysics")
struct ScrollPhysicsTests {
    let physics = ScrollPhysics()

    @Test("a press starts slow and reaches full speed after the ramp")
    func ramp() {
        let start = physics.velocity(heldFor: 0, dash: false)
        let mid = physics.velocity(heldFor: physics.rampTime / 2, dash: false)
        let full = physics.velocity(heldFor: physics.rampTime, dash: false)
        let later = physics.velocity(heldFor: 5, dash: false)
        #expect(abs(start - physics.speed * physics.startFraction) < 0.001)
        #expect(start < mid && mid < full)
        #expect(abs(full - physics.speed) < 0.001)
        #expect(abs(later - physics.speed) < 0.001)
    }

    @Test("dash uses its own speed, which may be slower")
    func dash() {
        var slowDash = ScrollPhysics()
        slowDash.dashSpeed = 300
        #expect(abs(slowDash.velocity(heldFor: 5, dash: true) - 300) < 0.001)
        #expect(physics.velocity(heldFor: 5, dash: true) > physics.velocity(heldFor: 5, dash: false))
    }

    @Test("page animation eases out from 0 to exactly 1")
    func page() {
        #expect(physics.pageProgress(0) == 0)
        #expect(physics.pageProgress(physics.pageAnimationTime) == 1)
        #expect(physics.pageProgress(10) == 1)
        // Ease-out: more than half done at the halfway point.
        #expect(physics.pageProgress(physics.pageAnimationTime / 2) > 0.5)
    }

    @Test("directions point the right way (+y is down)")
    func directions() {
        #expect(ScrollDirection.down.vector.dy == 1)
        #expect(ScrollDirection.up.vector.dy == -1)
        #expect(ScrollDirection.right.vector.dx == 1)
        #expect(ScrollDirection.left.vector.dx == -1)
    }
}

@Suite("GridGeometry")
struct GridGeometryTests {
    let screen = CGRect(x: 0, y: 0, width: 900, height: 600)

    @Test("cells go row by row from the top-left")
    func cells() {
        #expect(GridGeometry.cell(0, of: screen) == CGRect(x: 0, y: 0, width: 300, height: 200))
        #expect(GridGeometry.cell(4, of: screen) == CGRect(x: 300, y: 200, width: 300, height: 200))
        #expect(GridGeometry.cell(8, of: screen) == CGRect(x: 600, y: 400, width: 300, height: 200))
    }

    @Test("zooming three times reaches a small target")
    func zoom() {
        var rect = screen
        for _ in 0..<3 { rect = GridGeometry.cell(4, of: rect) }
        #expect(rect.width < 40 && rect.height < 30)
        #expect(rect.center == screen.center)
    }
}
