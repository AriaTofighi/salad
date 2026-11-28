// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// The numbers behind smooth keyboard scrolling (PLAN.md §4.8). Pure, so it's testable.
public struct ScrollPhysics: Sendable, Equatable {
    /// Points per second while a scroll key is held, once up to speed.
    public var speed: CGFloat = 1_100
    /// Points per second while Shift is also held ("dash"). Set separately from `speed`; it
    /// may be slower if you prefer precise scrolling with Shift.
    public var dashSpeed: CGFloat = 3_300
    /// Seconds to ramp from a crawl to full speed, so a tap moves a little and a hold flies.
    public var rampTime: CGFloat = 0.18
    /// Fraction of full speed at the very start of a press.
    public var startFraction: CGFloat = 0.35
    /// Seconds a half-page (d/u) animation takes.
    public var pageAnimationTime: CGFloat = 0.16

    public init() {}

    /// Speed after a key has been held for `elapsed` seconds.
    public func velocity(heldFor elapsed: CGFloat, dash: Bool) -> CGFloat {
        let full = dash ? dashSpeed : speed
        let progress = min(max(elapsed / max(rampTime, 0.001), 0), 1)
        // Ease-in: starts at `startFraction`, reaches 1 at `rampTime`.
        let eased = startFraction + (1 - startFraction) * (progress * progress * (3 - 2 * progress))
        return full * eased
    }

    /// How far (0…1) a page animation should be after `elapsed` seconds (ease-out).
    public func pageProgress(_ elapsed: CGFloat) -> CGFloat {
        let t = min(max(elapsed / max(pageAnimationTime, 0.001), 0), 1)
        return 1 - (1 - t) * (1 - t) * (1 - t)
    }
}

/// Which way a scroll key moves the content into view.
public enum ScrollDirection: Sendable, Hashable, CaseIterable {
    case up, down, left, right

    /// Unit vector in screen terms: +y is down, +x is right.
    public var vector: CGVector {
        switch self {
        case .up: CGVector(dx: 0, dy: -1)
        case .down: CGVector(dx: 0, dy: 1)
        case .left: CGVector(dx: -1, dy: 0)
        case .right: CGVector(dx: 1, dy: 0)
        }
    }
}
