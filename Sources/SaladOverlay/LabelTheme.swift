// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// How labels look (PLAN.md §4.6, F15). Phase 1 ships the Classic theme; the others and the
/// appearance settings arrive in Phase 5.
public struct LabelTheme: Sendable {
    public var background: NSColor
    public var border: NSColor
    public var text: NSColor
    /// Colour of the letters already typed.
    public var typedText: NSColor
    public var fontSize: CGFloat
    public var cornerRadius: CGFloat
    public var horizontalPadding: CGFloat
    public var verticalPadding: CGFloat

    public static let classic = LabelTheme(
        background: NSColor(srgbRed: 1.0, green: 0.86, blue: 0.2, alpha: 1),
        border: NSColor(srgbRed: 0.55, green: 0.42, blue: 0.0, alpha: 0.9),
        text: NSColor(srgbRed: 0.1, green: 0.08, blue: 0.0, alpha: 1),
        typedText: NSColor(srgbRed: 0.1, green: 0.08, blue: 0.0, alpha: 0.35),
        fontSize: 11, cornerRadius: 3, horizontalPadding: 3, verticalPadding: 1)

    public var font: NSFont {
        NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
    }
}
