// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreGraphics

/// Converts between the two global coordinate systems macOS uses (PLAN.md §4.6).
///
/// - **AX / Quartz** (accessibility, `CGEvent`, `CGWindowList`): origin at the top-left of the
///   primary screen, y grows downward.
/// - **Cocoa** (`NSScreen`, `NSWindow`): origin at the bottom-left of the primary screen,
///   y grows upward.
///
/// A rect `(x, y, w, h)` maps to `(x, primaryHeight − (y + h), w, h)`. Using `y` instead of
/// `y + h` would shift every box up by its own height. The mapping is its own inverse.
public struct CoordinateSpace: Sendable, Equatable {
    /// Height of the primary screen (the one whose Cocoa frame origin is `(0, 0)`).
    public let primaryHeight: CGFloat

    public init(primaryHeight: CGFloat) {
        self.primaryHeight = primaryHeight
    }

    /// The current screen arrangement, or `nil` while macOS reports no screens
    /// (it can, briefly, during display reconfiguration).
    @MainActor
    public static func current() -> CoordinateSpace? {
        guard let primary = NSScreen.screens.first else { return nil }
        return CoordinateSpace(primaryHeight: primary.frame.height)
    }

    public func cocoaRect(fromAX rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public func axRect(fromCocoa rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public func cocoaPoint(fromAX point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}

extension CGRect {
    /// Intersection over union: 1 for identical rects, 0 for disjoint or empty ones.
    public func iou(_ other: CGRect) -> CGFloat {
        let overlap = intersection(other)
        guard !overlap.isNull, !overlap.isEmpty else { return 0 }
        let inter = overlap.width * overlap.height
        let union = width * height + other.width * other.height - inter
        return union > 0 ? inter / union : 0
    }

    public var center: CGPoint { CGPoint(x: midX, y: midY) }
}
