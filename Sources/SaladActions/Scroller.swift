// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import ApplicationServices
import QuartzCore
import SaladAX
import SaladKit

/// Smooth keyboard scrolling (PLAN.md §4.8).
///
/// macOS delivers scroll-wheel events to whatever is under the real pointer, so `begin(in:)`
/// moves the pointer into the scroll area and `end()` puts it back. While a key is held, a
/// display-link loop posts small pixel steps that ease up to full speed.
@MainActor
public final class Scroller: NSObject {
    public var physics = ScrollPhysics()

    private let pool: AXWorkerPool
    private var area: CGRect?
    private var savedCursor: CGPoint?
    /// Held directions and when each press started (display-link time).
    private var held: [ScrollDirection: CFTimeInterval] = [:]
    /// A running half-page animation: total distance, start time, distance already sent.
    private var page: (distance: CGFloat, start: CFTimeInterval, sent: CGFloat)?
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?
    /// Sub-pixel leftovers, so slow speeds still add up to whole pixels.
    private var remainder = CGVector.zero
    /// A private event source, so the physical Shift (held for dash) isn't merged into our
    /// events: Shift + vertical wheel means horizontal scrolling in many apps.
    private let source = CGEventSource(stateID: .privateState)

    public init(pool: AXWorkerPool) {
        self.pool = pool
    }

    public var isActive: Bool { area != nil }

    /// Starts scrolling `area` (AX coordinates): moves the pointer to its centre.
    public func begin(in area: CGRect) {
        if savedCursor == nil { savedCursor = CGEvent(source: nil)?.location }
        self.area = area
        CGWarpMouseCursorPosition(area.center)
    }

    public func press(_ direction: ScrollDirection) {
        guard area != nil, held[direction] == nil else { return }
        held[direction] = CACurrentMediaTime()
        startLink()
    }

    public func release(_ direction: ScrollDirection) {
        held[direction] = nil
    }

    /// Half the area's height down or up, animated (d / u).
    public func halfPage(down: Bool) {
        guard let area else { return }
        page = (distance: (down ? 1 : -1) * area.height / 2, start: CACurrentMediaTime(), sent: 0)
        startLink()
    }

    /// Jumps to the top or bottom (gg / G). Sets the scroll bar directly where the app allows
    /// it; otherwise scrolls a long way.
    public func toEdge(top: Bool, verticalBar: AXElement?, pid: pid_t) {
        let fallback = { @MainActor [weak self] in
            for _ in 0..<40 { self?.post(CGVector(dx: 0, dy: top ? -5_000 : 5_000)) }
        }
        guard let verticalBar else { return fallback() }
        pool.perform(pid: pid) {
            let status = verticalBar.set("AXValue", to: NSNumber(value: top ? 0.0 : 1.0))
            guard status != .success else { return }
            Log.actions.info("Scroll bar refused AXValue (\(status.rawValue, privacy: .public)); scrolling instead")
            DispatchQueue.main.async { MainActor.assumeIsolated { fallback() } }
        }
    }

    /// Stops scrolling and puts the pointer back where it was.
    public func end() {
        held.removeAll()
        page = nil
        stopLink()
        area = nil
        if let savedCursor {
            CGWarpMouseCursorPosition(savedCursor)
            self.savedCursor = nil
        }
    }

    // MARK: Loop

    private func startLink() {
        guard link == nil else { return }
        let screen =
            area.flatMap { area in
                NSScreen.screens.first { screen in
                    CoordinateSpace.current().map { screen.frame.contains($0.cocoaPoint(fromAX: area.center)) } ?? false
                }
            } ?? NSScreen.main
        guard let screen else { return }
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTick = nil
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
        lastTick = nil
        remainder = .zero
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(now - (lastTick ?? now - 1.0 / 60), 0.05)
        lastTick = now

        var delta = CGVector.zero
        let dash = CGEventSource.flagsState(.hidSystemState).contains(.maskShift)
        for (direction, start) in held {
            let speed = physics.velocity(heldFor: CGFloat(now - start), dash: dash) * CGFloat(dt)
            delta.dx += direction.vector.dx * speed
            delta.dy += direction.vector.dy * speed
        }
        if var running = page {
            let target = running.distance * physics.pageProgress(CGFloat(now - running.start))
            delta.dy += target - running.sent
            running.sent = target
            page = abs(target - running.distance) < 0.5 ? nil : running
        }

        post(delta)
        if held.isEmpty, page == nil { stopLink() }
    }

    /// Posts a scroll of `delta` points: +dy shows content further down, +dx further right.
    private func post(_ delta: CGVector) {
        remainder.dx += delta.dx
        remainder.dy += delta.dy
        let dx = Int32(remainder.dx.rounded(.towardZero))
        let dy = Int32(remainder.dy.rounded(.towardZero))
        guard dx != 0 || dy != 0 else { return }
        remainder.dx -= CGFloat(dx)
        remainder.dy -= CGFloat(dy)

        // Wheel values are the other way round: positive wheel1 scrolls toward the top.
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: -dy, wheel2: -dx, wheel3: 0)
        else { return }
        event.flags = []
        event.post(tap: .cghidEventTap)
    }
}
