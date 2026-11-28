// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// What discovery learned about one actionable element, captured once per activation.
public struct UIElementSnapshot: Sendable {
    public let element: AXElement
    public let role: String
    public let subrole: String?
    /// Title or description, for logs now and search in Phase 2.
    public let title: String?
    /// Global AX / Quartz coordinates (top-left origin), already clipped to what's visible.
    public let frame: CGRect
    /// Whether `AXPress` is expected to work, so clicking needn't move the mouse.
    public let canPress: Bool
    public let depth: Int

    public init(
        element: AXElement, role: String, subrole: String?, title: String?, frame: CGRect,
        canPress: Bool, depth: Int
    ) {
        self.element = element
        self.role = role
        self.subrole = subrole
        self.title = title
        self.frame = frame
        self.canPress = canPress
        self.depth = depth
    }
}

/// Which elements get a label, and how the walker treats each role (PLAN.md §4.3).
public enum Actionability {
    /// Roles that are clickable by definition.
    public static let actionableRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
        "AXMenuItem", "AXMenuBarItem", "AXTextField", "AXTextArea", "AXComboBox", "AXSlider",
        "AXIncrementor", "AXDisclosureTriangle", "AXColorWell", "AXDockItem", "AXRow",
    ]

    /// Roles that are clickable only when they expose an action. Checking actions costs an
    /// extra IPC call, so it's done only for these.
    public static let probedRoles: Set<String> = ["AXImage", "AXStaticText", "AXCell", "AXGroup"]

    /// Actions that make a probed element worth labelling. `AXShowMenu` alone doesn't count:
    /// SwiftUI gives plain text a context-menu action, which would put a label on every word.
    public static let clickActions: Set<String> = ["AXPress", "AXOpen", "AXConfirm", "AXPick"]

    /// Roles whose subtree never holds anything else to label. The walker stops at them.
    public static let leafRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
        "AXTextField", "AXTextArea", "AXComboBox", "AXSlider", "AXIncrementor", "AXDisclosureTriangle",
        "AXStaticText", "AXImage", "AXColorWell", "AXScrollBar", "AXValueIndicator", "AXBusyIndicator",
        "AXProgressIndicator",
    ]

    /// Roles where `AXPress` is not the right way to click: text inputs need the caret placed,
    /// and rows and cells select on a real click.
    public static let mouseClickRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXRow", "AXCell"]

    /// Whether an element with this role (and, for probed roles, these actions) gets a label.
    public static func isActionable(role: String, actions: [String]?) -> Bool {
        if actionableRoles.contains(role) { return true }
        guard let actions else { return false }
        return actions.contains { clickActions.contains($0) }
    }

    /// Whether clicking should try `AXPress` first.
    public static func prefersPress(role: String, actions: [String]?) -> Bool {
        guard !mouseClickRoles.contains(role) else { return false }
        if let actions { return actions.contains("AXPress") }
        return actionableRoles.contains(role)
    }
}
