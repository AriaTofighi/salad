// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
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

@Suite("ClickerFallback")
struct ClickerFallbackTests {
    @Test("only unambiguous, fast AXPress failures trigger mouse fallback")
    func statusAndFreshness() {
        #expect(Clicker.shouldFallback(after: .actionUnsupported, elapsed: .milliseconds(20)))
        #expect(Clicker.shouldFallback(after: .notImplemented, elapsed: .milliseconds(20)))
        #expect(Clicker.shouldFallback(after: .actionUnsupported, elapsed: Clicker.fallbackTimeLimit))

        // Ambiguous or stale errors must not fire a delayed coordinate click.
        #expect(!Clicker.shouldFallback(after: .cannotComplete, elapsed: .milliseconds(20)))
        #expect(!Clicker.shouldFallback(after: .invalidUIElement, elapsed: .milliseconds(20)))
        #expect(!Clicker.shouldFallback(after: .failure, elapsed: .milliseconds(20)))
        #expect(!Clicker.shouldFallback(after: .apiDisabled, elapsed: .milliseconds(20)))
        #expect(!Clicker.shouldFallback(after: .success, elapsed: .milliseconds(20)))
        #expect(
            !Clicker.shouldFallback(after: .actionUnsupported, elapsed: Clicker.fallbackTimeLimit + .milliseconds(1)))
    }

    @Test("live target revalidation rejects moved, vanished, or disabled elements")
    func liveTarget() {
        let frame = CGRect(x: 100, y: 200, width: 80, height: 30)
        let center = CGPoint(x: 140, y: 215)
        #expect(Clicker.isLiveTargetValid(frame: frame, enabled: true, point: center))
        #expect(Clicker.isLiveTargetValid(frame: frame, enabled: nil, point: center))

        #expect(!Clicker.isLiveTargetValid(frame: frame, enabled: false, point: center))
        #expect(!Clicker.isLiveTargetValid(frame: nil, enabled: true, point: center))
        #expect(!Clicker.isLiveTargetValid(frame: .zero, enabled: true, point: center))
        #expect(
            !Clicker.isLiveTargetValid(
                frame: CGRect(x: 300, y: 200, width: 80, height: 30), enabled: true, point: center))
    }

    @Test("point ownership blocks fallback when another app or dialog covers the target")
    func pointOwnership() {
        let point = CGPoint(x: 150, y: 150)
        let appWindow = Clicker.ScreenWindow(
            pid: 10, windowID: 100, frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 0)
        let dialogWindow = Clicker.ScreenWindow(
            pid: 10, windowID: 101, frame: CGRect(x: 100, y: 100, width: 200, height: 200), layer: 8)
        let otherAppWindow = Clicker.ScreenWindow(
            pid: 20, windowID: 200, frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 0)
        let saladOverlay = Clicker.ScreenWindow(
            pid: 99, windowID: 999, frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 25)

        // Target's own window is uncovered (Salad's own overlay is ignored for other apps).
        #expect(
            Clicker.isPointOwnedByTarget(
                point, pid: 10, windowID: 100, role: "AXButton", frontmostPID: 10,
                windows: [saladOverlay, appWindow], ownPID: 99))

        // Another app switched in front of point.
        #expect(
            !Clicker.isPointOwnedByTarget(
                point, pid: 10, windowID: 100, role: "AXButton", frontmostPID: 20,
                windows: [otherAppWindow, appWindow], ownPID: 99))

        // Same app opened a modal dialog over point.
        #expect(
            !Clicker.isPointOwnedByTarget(
                point, pid: 10, windowID: 100, role: "AXButton", frontmostPID: 10,
                windows: [dialogWindow, appWindow], ownPID: 99))

        // Uncovered background window in All-Windows mode still passes when window matches.
        #expect(
            Clicker.isPointOwnedByTarget(
                point, pid: 10, windowID: 100, role: "AXButton", frontmostPID: 20,
                windows: [appWindow], ownPID: 99))

        // Menu bar item ignores the menu bar layer and checks the frontmost app.
        let menuBar = Clicker.ScreenWindow(
            pid: 1, windowID: 50, frame: CGRect(x: 0, y: 0, width: 1440, height: 30),
            layer: Int(CGWindowLevelForKey(.mainMenuWindow)))
        #expect(
            Clicker.isPointOwnedByTarget(
                CGPoint(x: 100, y: 12), pid: 10, windowID: nil, role: "AXMenuBarItem", frontmostPID: 10,
                windows: [menuBar], ownPID: 99))
        #expect(
            !Clicker.isPointOwnedByTarget(
                CGPoint(x: 100, y: 12), pid: 10, windowID: nil, role: "AXMenuBarItem", frontmostPID: 20,
                windows: [menuBar], ownPID: 99))
    }
}
