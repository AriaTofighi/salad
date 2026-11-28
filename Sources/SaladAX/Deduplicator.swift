// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import SaladKit

/// Removes elements that are really the same control (PLAN.md §4.3, "De-duplication").
///
/// Apps often nest several actionable elements in the same spot (a row and its cell, a button
/// and its image). When two frames overlap by at least `threshold` IoU, only one keeps a label:
/// the one `AXPress` works on, then the deeper (more specific) one.
public enum Deduplicator {
    public static func deduplicate(_ items: [UIElementSnapshot], threshold: CGFloat = 0.85) -> [UIElementSnapshot] {
        guard items.count > 1 else { return items }

        let order = items.indices.sorted { items[$0].frame.minX < items[$1].frame.minX }
        var removed = Set<Int>()

        for (position, i) in order.enumerated() where !removed.contains(i) {
            let a = items[i].frame
            // Two rects with IoU ≥ 0.85 start within ~15% of the wider one's width of each other.
            let reach = a.width * 0.2 + 2
            for j in order[(position + 1)...] {
                let b = items[j].frame
                if b.minX - a.minX > reach { break }
                guard !removed.contains(j), a.iou(b) >= threshold else { continue }
                if isBetter(items[j], than: items[i]) {
                    removed.insert(i)
                    break
                } else {
                    removed.insert(j)
                }
            }
        }
        return items.indices.filter { !removed.contains($0) }.map { items[$0] }
    }

    static func isBetter(_ a: UIElementSnapshot, than b: UIElementSnapshot) -> Bool {
        if a.canPress != b.canPress { return a.canPress }
        return a.depth > b.depth
    }

    /// Reading order: top to bottom in 8-point bands, then left to right. Labels are handed out
    /// in this order, so the shortest labels go to the top-left.
    public static func readingOrder(_ items: [UIElementSnapshot]) -> [UIElementSnapshot] {
        items.sorted { a, b in
            let bandA = Int(a.frame.minY / 8)
            let bandB = Int(b.frame.minY / 8)
            return bandA != bandB ? bandA < bandB : a.frame.minX < b.frame.minX
        }
    }
}
