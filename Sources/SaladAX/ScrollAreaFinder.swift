// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

/// One scrollable region of a window (PLAN.md §4.8).
public struct ScrollArea: Sendable {
    public let element: AXElement
    /// Visible frame in AX coordinates.
    public let frame: CGRect
    public let verticalBar: AXElement?
    public let horizontalBar: AXElement?

    public init(element: AXElement, frame: CGRect, verticalBar: AXElement?, horizontalBar: AXElement?) {
        self.element = element
        self.frame = frame
        self.verticalBar = verticalBar
        self.horizontalBar = horizontalBar
    }

    public var isScrollable: Bool { verticalBar != nil || horizontalBar != nil }
}

/// Finds the scroll areas of an app's focused window. When it has none, the window itself is
/// returned as the one area, so scroll mode always has something to scroll.
public final class ScrollAreaFinder: Sendable {
    public struct Result: Sendable {
        public let pid: pid_t
        /// In order: largest first. `initial` is the one to start with.
        public let areas: [ScrollArea]
        public let initial: Int
        public let windowFrame: CGRect?
        public let duration: Duration
    }

    private let pool: AXWorkerPool

    public init(pool: AXWorkerPool) {
        self.pool = pool
    }

    /// - Parameter cursor: Pointer position (AX coordinates); the area under it is the initial one.
    public func find(pid: pid_t, visibleArea: CGRect, cursor: CGPoint) async -> Result {
        await pool.run(pid: pid) {
            Self.findSync(pid: pid, visibleArea: visibleArea, cursor: cursor)
        }
    }

    /// Smallest scroll area worth offering, in points.
    static let minimumSide: CGFloat = 40

    static func findSync(pid: pid_t, visibleArea: CGRect, cursor: CGPoint) -> Result {
        let start = ContinuousClock.now
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.15)

        guard let window = app.element("AXFocusedWindow") ?? app.element("AXMainWindow") else {
            return Result(pid: pid, areas: [], initial: 0, windowFrame: nil, duration: ContinuousClock.now - start)
        }
        let windowValues = window.values(["AXPosition", "AXSize"])
        let windowFrame = AXDecode.point(windowValues[0]).flatMap { origin in
            AXDecode.size(windowValues[1]).map { CGRect(origin: origin, size: $0) }
        }

        var found: [ScrollArea] = []
        var stack: [(AXElement, Int, CGRect)] = [
            (window, 0, windowFrame.map { $0.intersection(visibleArea) } ?? visibleArea)
        ]
        var visited = 0

        // Web pages can hold thousands of nodes; scroll containers inside them are rare enough
        // that a smaller budget there keeps scroll mode instant.
        var webNodes = 0
        while let (element, depth, clip) = stack.popLast(), visited < 4_000 {
            visited += 1
            let values = element.values(["AXRole", "AXPosition", "AXSize"])
            guard let role = values[0] as? String else { continue }
            let frame = AXDecode.point(values[1]).flatMap { origin in
                AXDecode.size(values[2]).map { CGRect(origin: origin, size: $0) }
            }
            if let frame, !frame.isEmpty, !frame.intersects(clip) { continue }

            var childClip = clip
            if role == "AXScrollArea", let frame {
                let visible = frame.intersection(clip)
                if !visible.isNull, visible.width >= minimumSide, visible.height >= minimumSide {
                    found.append(
                        ScrollArea(
                            element: element, frame: visible, verticalBar: element.element("AXVerticalScrollBar"),
                            horizontalBar: element.element("AXHorizontalScrollBar")))
                }
                childClip = visible.isNull ? clip : visible
            }

            guard depth < 40, !TreeWalker.scrollSearchLeafRoles.contains(role) else { continue }
            if role == "AXWebArea" || webNodes > 0 {
                webNodes += 1
                if webNodes > 600 { continue }
            }
            for child in element.elements("AXChildren").reversed() {
                stack.append((child, depth + 1, childClip))
            }
        }

        // Prefer areas that can actually scroll; keep the rest only if none can.
        var areas = found.filter(\.isScrollable)
        if areas.isEmpty { areas = found }
        if areas.isEmpty, let windowFrame {
            areas = [
                ScrollArea(
                    element: window, frame: windowFrame.intersection(visibleArea), verticalBar: nil, horizontalBar: nil)
            ]
        }

        let ordered = ScrollAreaOrdering.order(areas.map(\.frame), cursor: cursor)
        return Result(
            pid: pid, areas: ordered.order.map { areas[$0] }, initial: ordered.initial, windowFrame: windowFrame,
            duration: ContinuousClock.now - start)
    }
}

/// How scroll areas are numbered and which one starts active. Pure, so it's testable.
public enum ScrollAreaOrdering {
    /// - Returns: `order`: indices largest area first. `initial`: position in `order` of the
    ///   smallest area under the cursor (the most specific one), or 0 if none is.
    public static func order(_ frames: [CGRect], cursor: CGPoint) -> (order: [Int], initial: Int) {
        let order = frames.indices.sorted { a, b in
            let areaA = frames[a].width * frames[a].height
            let areaB = frames[b].width * frames[b].height
            if areaA != areaB { return areaA > areaB }
            return frames[a].minY != frames[b].minY ? frames[a].minY < frames[b].minY : frames[a].minX < frames[b].minX
        }
        let underCursor = order.enumerated().filter { frames[$0.element].contains(cursor) }
        let initial = underCursor.last?.offset ?? 0  // last = smallest, since sorted largest first
        return (order, initial)
    }
}
