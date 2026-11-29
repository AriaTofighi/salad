// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// The 3×3 division grid mode zooms through (PLAN.md §4.13).
public enum GridGeometry {
    /// Cell 0…8, row by row from the top-left, of `rect` (AX coordinates, y grows downward).
    public static func cell(_ index: Int, of rect: CGRect) -> CGRect {
        let width = rect.width / 3
        let height = rect.height / 3
        return CGRect(
            x: rect.minX + CGFloat(index % 3) * width, y: rect.minY + CGFloat(index / 3) * height, width: width,
            height: height)
    }
}
