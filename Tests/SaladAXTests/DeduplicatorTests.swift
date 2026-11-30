// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import CoreGraphics
import Testing

@testable import SaladAX

@Suite("Deduplicator and Actionability")
struct DeduplicatorTests {
    /// Any AXUIElement works as a placeholder; creating one needs no permission.
    let dummy = AXElement.application(pid: getpid())

    func item(_ frame: CGRect, press: Bool = true, depth: Int = 0, role: String = "AXButton") -> UIElementSnapshot {
        UIElementSnapshot(
            element: dummy, role: role, subrole: nil, frame: frame, canPress: press, depth: depth)
    }

    @Test("nearly identical frames collapse to one, preferring the pressable element")
    func prefersPressable() {
        let row = item(CGRect(x: 0, y: 0, width: 200, height: 20), press: false, depth: 3, role: "AXRow")
        let button = item(CGRect(x: 1, y: 0, width: 199, height: 20), press: true, depth: 2)
        let result = Deduplicator.deduplicate([row, button])
        #expect(result.count == 1)
        #expect(result[0].role == "AXButton")
    }

    @Test("with equal pressability, the deeper element wins")
    func prefersDeeper() {
        let outer = item(CGRect(x: 0, y: 0, width: 50, height: 50), depth: 1)
        let inner = item(CGRect(x: 0, y: 0, width: 50, height: 49), depth: 4)
        #expect(Deduplicator.deduplicate([outer, inner]).map(\.depth) == [4])
    }

    @Test("separate controls are all kept")
    func keepsDistinct() {
        let items = (0..<10).map { item(CGRect(x: $0 * 30, y: 0, width: 25, height: 20)) }
        #expect(Deduplicator.deduplicate(items).count == 10)
    }

    @Test("a small control inside a big one is kept")
    func keepsNested() {
        let big = item(CGRect(x: 0, y: 0, width: 300, height: 100))
        let small = item(CGRect(x: 10, y: 10, width: 20, height: 20))
        #expect(Deduplicator.deduplicate([big, small]).count == 2)
    }

    @Test("reading order is top to bottom, then left to right")
    func readingOrder() {
        let a = item(CGRect(x: 100, y: 10, width: 10, height: 10))
        let b = item(CGRect(x: 5, y: 12, width: 10, height: 10))  // same 8pt band as a? 10/8=1, 12/8=1
        let c = item(CGRect(x: 0, y: 100, width: 10, height: 10))
        let ordered = Deduplicator.readingOrder([c, a, b]).map(\.frame.minX)
        #expect(ordered == [5, 100, 0])
    }

    @Test("actionability: roles, probed roles and actions")
    func actionability() {
        #expect(Actionability.isActionable(role: "AXButton", actions: nil))
        #expect(!Actionability.isActionable(role: "AXGroup", actions: nil))
        #expect(!Actionability.isActionable(role: "AXImage", actions: []))
        #expect(Actionability.isActionable(role: "AXImage", actions: ["AXPress"]))
        #expect(Actionability.isActionable(role: "AXStaticText", actions: ["AXPress"]))
        // A context menu alone doesn't make text a click target.
        #expect(!Actionability.isActionable(role: "AXStaticText", actions: ["AXShowMenu"]))
    }

    @Test("text fields and rows are clicked with the mouse, buttons with AXPress")
    func clickMethod() {
        #expect(Actionability.prefersPress(role: "AXButton", actions: nil))
        #expect(!Actionability.prefersPress(role: "AXTextField", actions: nil))
        #expect(!Actionability.prefersPress(role: "AXRow", actions: ["AXPress"]))
        #expect(!Actionability.prefersPress(role: "AXImage", actions: ["AXOpen"]))
    }
}

@Suite("ScrollAreaOrdering")
struct ScrollAreaOrderingTests {
    let sidebar = CGRect(x: 0, y: 0, width: 200, height: 600)
    let content = CGRect(x: 200, y: 0, width: 800, height: 600)
    let inset = CGRect(x: 300, y: 100, width: 300, height: 200)  // nested inside content

    @Test("largest area gets number 0")
    func largestFirst() {
        let result = ScrollAreaOrdering.order([sidebar, content], cursor: CGPoint(x: -10, y: -10))
        #expect(result.order == [1, 0])
        #expect(result.initial == 0)
    }

    @Test("the area under the cursor starts active")
    func underCursor() {
        let result = ScrollAreaOrdering.order([sidebar, content], cursor: CGPoint(x: 50, y: 50))
        #expect(result.order[result.initial] == 0)
    }

    @Test("with nested areas under the cursor, the smallest (innermost) wins")
    func innermost() {
        let result = ScrollAreaOrdering.order([content, inset, sidebar], cursor: CGPoint(x: 400, y: 150))
        #expect(result.order[result.initial] == 1)
    }
}

@Suite("AllWindows")
struct AllWindowsTests {
    let back = AllWindows.Window(pid: 1, frame: CGRect(x: 0, y: 0, width: 500, height: 400), order: 1)
    let front = AllWindows.Window(pid: 2, frame: CGRect(x: 300, y: 0, width: 400, height: 400), order: 0)

    @Test("a point behind a window in front is covered; elsewhere it isn't")
    func covered() {
        let windows = [front, back]
        #expect(AllWindows.isCovered(CGPoint(x: 400, y: 100), order: 1, in: windows))
        #expect(!AllWindows.isCovered(CGPoint(x: 100, y: 100), order: 1, in: windows))
        #expect(!AllWindows.isCovered(CGPoint(x: 400, y: 100), order: 0, in: windows))
    }

    @Test("ignored windows still occlude windows behind them but are skipped for discovery")
    func ignoredWindowsStillOcclude() {
        let active = AllWindows.Window(pid: 1, frame: CGRect(x: 0, y: 0, width: 200, height: 200), order: 0)
        let ignored = AllWindows.Window(
            pid: 2, frame: CGRect(x: 200, y: 0, width: 400, height: 400), order: 1, isIgnored: true)
        let hidden = AllWindows.Window(pid: 3, frame: CGRect(x: 250, y: 50, width: 300, height: 300), order: 2)
        let windows = [active, ignored, hidden]

        #expect(AllWindows.discoverable(windows).map(\.pid) == [1, 3])
        #expect(AllWindows.isCovered(CGPoint(x: 300, y: 100), order: 2, in: windows))
    }
}

@Suite("RepeatTarget")
struct RepeatTargetTests {
    let elemA = AXElement.application(pid: 10)
    let elemB = AXElement.application(pid: 20)

    @Test("exact element match returns the fresh frame from the current window")
    func exactMatchUsesFreshFrame() {
        let previous = UIElementSnapshot(
            element: elemA, role: "AXRow", subrole: nil, frame: CGRect(x: 10, y: 10, width: 100, height: 20),
            canPress: false, depth: 2)
        let moved = UIElementSnapshot(
            element: elemA, role: "AXRow", subrole: nil, frame: CGRect(x: 10, y: 80, width: 100, height: 20),
            canPress: false, depth: 2)

        let resolved = UIElementSnapshot.resolveRepeat(
            previous: previous, previousPID: 10, previousWindowID: 100,
            in: [moved], elementPIDs: nil, sessionPID: 10, sessionWindowID: 100)
        #expect(resolved?.snapshot.frame == moved.frame)
        #expect(resolved?.pid == 10)
    }

    @Test("switching documents in the same app rejects repeat")
    func differentWindowRejected() {
        let previous = UIElementSnapshot(
            element: elemA, role: "AXButton", subrole: nil, text: ElementText(title: "Save"),
            frame: CGRect(x: 10, y: 10, width: 80, height: 24), canPress: true, depth: 1,
            signature: "Window>Button#@Save")
        let otherDocButton = UIElementSnapshot(
            element: elemA, role: "AXButton", subrole: nil, text: ElementText(title: "Save"),
            frame: CGRect(x: 10, y: 10, width: 80, height: 24), canPress: true, depth: 1,
            signature: "Window>Button#@Save")

        let resolved = UIElementSnapshot.resolveRepeat(
            previous: previous, previousPID: 10, previousWindowID: 100,
            in: [otherDocButton], elementPIDs: nil, sessionPID: 10, sessionWindowID: 200)
        #expect(resolved == nil)
    }

    @Test("rebuilt control matches only by unique named signature in the same window")
    func signatureFallbackRequiresUniqueNamedMatch() {
        let previous = UIElementSnapshot(
            element: elemA, role: "AXButton", subrole: nil, text: ElementText(title: "Next"),
            frame: CGRect(x: 10, y: 10, width: 80, height: 24), canPress: true, depth: 1,
            signature: "Window>Button#@Next")
        let rebuilt = UIElementSnapshot(
            element: elemB, role: "AXButton", subrole: nil, text: ElementText(title: "Next"),
            frame: CGRect(x: 20, y: 30, width: 80, height: 24), canPress: true, depth: 1,
            signature: "Window>Button#@Next")

        // Unique named control in the same window resolves to the rebuilt snapshot.
        let unique = UIElementSnapshot.resolveRepeat(
            previous: previous, previousPID: 10, previousWindowID: 100,
            in: [rebuilt], elementPIDs: nil, sessionPID: 10, sessionWindowID: 100)
        #expect(unique?.snapshot.frame == rebuilt.frame)

        // Duplicate signature is ambiguous and rejected.
        let ambiguous = UIElementSnapshot.resolveRepeat(
            previous: previous, previousPID: 10, previousWindowID: 100,
            in: [rebuilt, rebuilt], elementPIDs: nil, sessionPID: 10, sessionWindowID: 100)
        #expect(ambiguous == nil)

        // Unnamed controls (e.g. generic rows) must not match a different element by signature.
        let unnamedPrev = UIElementSnapshot(
            element: elemA, role: "AXRow", subrole: nil, frame: CGRect(x: 0, y: 0, width: 100, height: 20),
            canPress: false, depth: 2, signature: "Table>Row#@")
        let unnamedOther = UIElementSnapshot(
            element: elemB, role: "AXRow", subrole: nil, frame: CGRect(x: 0, y: 40, width: 100, height: 20),
            canPress: false, depth: 2, signature: "Table>Row#@")
        let rejected = UIElementSnapshot.resolveRepeat(
            previous: unnamedPrev, previousPID: 10, previousWindowID: 100,
            in: [unnamedOther], elementPIDs: nil, sessionPID: 10, sessionWindowID: 100)
        #expect(rejected == nil)
    }

    @Test("vision elements are never repeated via shared placeholder AXElement")
    func visionRejected() {
        let visionA = UIElementSnapshot(
            element: elemA, role: "SaladVision", subrole: "control", frame: CGRect(x: 10, y: 10, width: 40, height: 20),
            canPress: false, depth: 0)
        let visionB = UIElementSnapshot(
            element: elemA, role: "SaladVision", subrole: "control", frame: CGRect(x: 90, y: 90, width: 40, height: 20),
            canPress: false, depth: 0)

        let resolved = UIElementSnapshot.resolveRepeat(
            previous: visionA, previousPID: 10, previousWindowID: 100,
            in: [visionB], elementPIDs: nil, sessionPID: 10, sessionWindowID: 100)
        #expect(resolved == nil)
    }
}
