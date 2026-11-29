// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// What to do with a target (PLAN.md F3, X4).
public enum ClickAction: String, Sendable, CaseIterable {
    case click
    case doubleClick
    case rightClick
    /// ⌘-click: opens links in a new tab, adds to selections.
    case commandClick
    /// Moves the pointer there without clicking (tooltips, hover menus).
    case hover
    /// Gives the element keyboard focus without clicking it.
    case focus
    /// Starts a drag from the element; the next label chosen is where it's dropped.
    case drag

    /// The action for confirming with Return (or Space in label mode, or the last letter of a
    /// label) while holding `modifiers`:
    ///
    /// | Held | Action |
    /// |---|---|
    /// | nothing | click |
    /// | ⇧ | right-click |
    /// | ⌘ | ⌘-click |
    /// | ⌥ | hover |
    /// | ⌃ | focus |
    /// | ⌥⇧ | drag (then pick where to drop) |
    ///
    /// Double-click is pressing Return again right after a click.
    public static func forConfirm(modifiers: CGEventFlags) -> ClickAction {
        let held = modifiers.intersection([.maskShift, .maskCommand, .maskAlternate, .maskControl])
        switch held {
        case [.maskShift]: return .rightClick
        case [.maskCommand]: return .commandClick
        case [.maskAlternate]: return .hover
        case [.maskControl]: return .focus
        case [.maskAlternate, .maskShift]: return .drag
        default: return .click
        }
    }
}
