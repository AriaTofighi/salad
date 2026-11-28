// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladKit

/// How labels look (PLAN.md §4.6, F15).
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
    public var borderWidth: CGFloat = 0.5
    public var shadowOpacity: Float = 0.25
    /// Whole-label opacity (0…1).
    public var opacity: Float = 1

    public static let classic = LabelTheme(
        background: NSColor(srgbRed: 1.0, green: 0.86, blue: 0.2, alpha: 1),
        border: NSColor(srgbRed: 0.55, green: 0.42, blue: 0.0, alpha: 0.9),
        text: NSColor(srgbRed: 0.1, green: 0.08, blue: 0.0, alpha: 1),
        typedText: NSColor(srgbRed: 0.1, green: 0.08, blue: 0.0, alpha: 0.35),
        fontSize: 11.5, cornerRadius: 3, horizontalPadding: 3, verticalPadding: 1)

    public static let dark = LabelTheme(
        background: NSColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 0.95),
        border: NSColor(white: 1, alpha: 0.18),
        text: .white,
        typedText: NSColor(white: 1, alpha: 0.35),
        fontSize: 11.5, cornerRadius: 3, horizontalPadding: 3, verticalPadding: 1)

    public static let light = LabelTheme(
        background: NSColor(white: 1, alpha: 0.97),
        border: NSColor(white: 0, alpha: 0.22),
        text: NSColor(white: 0.08, alpha: 1),
        typedText: NSColor(white: 0, alpha: 0.3),
        fontSize: 11.5, cornerRadius: 3, horizontalPadding: 3, verticalPadding: 1)

    /// Black on bright yellow with a thick border: readable on anything, and for low vision.
    public static let highContrast: LabelTheme = {
        var theme = LabelTheme(
            background: NSColor(srgbRed: 1, green: 0.95, blue: 0, alpha: 1), border: .black, text: .black,
            typedText: NSColor(white: 0, alpha: 0.4), fontSize: 11.5, cornerRadius: 2, horizontalPadding: 3,
            verticalPadding: 1)
        theme.borderWidth = 1.5
        theme.shadowOpacity = 0.5
        return theme
    }()

    /// Translucent, glass-like labels drawn with plain layer styling. Real Liquid Glass is
    /// reserved for big panels: hundreds of glass views would blow the render budget (PLAN.md §4.6).
    public static let glass: LabelTheme = {
        var theme = LabelTheme(
            background: NSColor(white: 1, alpha: 0.55), border: NSColor(white: 1, alpha: 0.7),
            text: NSColor(white: 0.05, alpha: 1), typedText: NSColor(white: 0, alpha: 0.3), fontSize: 11.5,
            cornerRadius: 6, horizontalPadding: 4, verticalPadding: 1)
        theme.shadowOpacity = 0.35
        return theme
    }()

    /// The theme for the user's appearance settings.
    public init(_ appearance: AppSettings.Appearance) {
        switch appearance.theme {
        case .classic: self = .classic
        case .dark: self = .dark
        case .light: self = .light
        case .highContrast: self = .highContrast
        case .glass: self = .glass
        }
        fontSize = CGFloat(appearance.size.fontSize)
        cornerRadius = CGFloat(appearance.cornerRadius)
        opacity = Float(min(max(appearance.opacity, 0.3), 1))
    }

    public init(
        background: NSColor, border: NSColor, text: NSColor, typedText: NSColor, fontSize: CGFloat,
        cornerRadius: CGFloat, horizontalPadding: CGFloat, verticalPadding: CGFloat
    ) {
        self.background = background
        self.border = border
        self.text = text
        self.typedText = typedText
        self.fontSize = fontSize
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }

    public var font: NSFont {
        NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
    }
}
