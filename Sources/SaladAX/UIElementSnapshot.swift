// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

/// Text that describes an element, for search (PLAN.md §4.5) and the inspector (F4).
/// Only collected when a mode asks for it; label mode skips it to stay fast.
public struct ElementText: Sendable, Equatable {
    public var title: String?
    public var description: String?
    public var help: String?
    public var placeholder: String?
    public var identifier: String?
    public var roleDescription: String?
    /// Text of static labels inside the element (e.g. a row's cells), joined with spaces.
    public var content: String?

    public init(
        title: String? = nil, description: String? = nil, help: String? = nil, placeholder: String? = nil,
        identifier: String? = nil, roleDescription: String? = nil, content: String? = nil
    ) {
        self.title = title
        self.description = description
        self.help = help
        self.placeholder = placeholder
        self.identifier = identifier
        self.roleDescription = roleDescription
        self.content = content
    }

    /// The best short name for the element.
    public var displayName: String? {
        title ?? description ?? content ?? placeholder ?? help
    }

    /// Appends descendant text, capped so a huge row can't bloat the index.
    mutating func appendContent(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let joined = content.map { $0 + " " + trimmed } ?? trimmed
        content = String(joined.prefix(160))
    }
}

/// What discovery learned about one actionable element, captured once per activation.
public struct UIElementSnapshot: Sendable {
    public let element: AXElement
    public let role: String
    public let subrole: String?
    public internal(set) var text: ElementText
    /// Global AX / Quartz coordinates (top-left origin), already clipped to what's visible.
    public let frame: CGRect
    /// Whether `AXPress` is expected to work, so clicking needn't move the mouse.
    public let canPress: Bool
    public let depth: Int
    /// Identifies "the same control" across activations, for stable labels (PLAN.md §4.4).
    public let signature: String

    /// Title or description, for logs.
    public var title: String? { text.displayName }

    public init(
        element: AXElement, role: String, subrole: String?, text: ElementText = ElementText(), frame: CGRect,
        canPress: Bool, depth: Int, signature: String = ""
    ) {
        self.element = element
        self.role = role
        self.subrole = subrole
        self.text = text
        self.frame = frame
        self.canPress = canPress
        self.depth = depth
        self.signature = signature
    }

    /// Resolves a previously acted-on control against the current discovery results so `.`
    /// (repeat) always uses a live control and current frame rather than stale coordinates.
    public static func resolveRepeat(
        previous: UIElementSnapshot,
        previousPID: pid_t,
        previousWindowID: CGWindowID?,
        in elements: [UIElementSnapshot],
        elementPIDs: [pid_t]?,
        sessionPID: pid_t,
        sessionWindowID: CGWindowID?
    ) -> (snapshot: UIElementSnapshot, pid: pid_t)? {
        guard previous.role != "SaladVision" else { return nil }
        let singleWindow = elementPIDs == nil
        if singleWindow {
            guard previousPID == sessionPID else { return nil }
            if let previousWindowID, let sessionWindowID, previousWindowID != sessionWindowID { return nil }
        }

        let candidates: [(snapshot: UIElementSnapshot, pid: pid_t)] = elements.indices.compactMap { index in
            let pid = elementPIDs?[index] ?? sessionPID
            guard pid == previousPID else { return nil }
            let element = elements[index]
            guard element.role != "SaladVision" else { return nil }
            return (element, pid)
        }

        if let exact = candidates.first(where: {
            $0.snapshot.element == previous.element && $0.snapshot.role == previous.role
        }) {
            return exact
        }

        let hasExplicitIdentity = previous.text.identifier != nil || previous.title != nil
        guard singleWindow, let previousWindowID, previousWindowID == sessionWindowID,
            !previous.signature.isEmpty, hasExplicitIdentity
        else { return nil }

        let signatureMatches = candidates.filter { $0.snapshot.signature == previous.signature }
        return signatureMatches.count == 1 ? signatureMatches[0] : nil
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

/// Builds element signatures for stable labels (PLAN.md §4.4).
///
/// A signature is the roles of the element's last few ancestors, its role and subrole, its
/// identifier and its name. Positions are left out, so a window can move or resize; window
/// titles are left out, so the same toolbar button keeps its label in every document.
public enum ElementSignature {
    public static func make(
        ancestry: [String], role: String, subrole: String?, identifier: String?, name: String?
    ) -> String {
        let path = ancestry.map { $0.replacingOccurrences(of: "AX", with: "") }.joined(separator: "/")
        let kind =
            role.replacingOccurrences(of: "AX", with: "")
            + (subrole.map { ":" + $0.replacingOccurrences(of: "AX", with: "") } ?? "")
        return "\(path)>\(kind)#\(identifier ?? "")@\(name.map { String($0.prefix(80)) } ?? "")"
    }
}
