// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

/// The accessibility inspector's data (PLAN.md X11): an app's tree with Salad's decision about
/// each element, so it's clear why something did or didn't get a label.
public enum InspectorWalker {
    public enum Decision: String, Sendable, CaseIterable {
        case labelled = "labelled"
        case notClickable = "not clickable"
        case disabled = "disabled"
        case tooSmall = "too small"
        case offScreen = "off screen"
        case insideLabel = "part of a labelled control"
        case container = "container"
    }

    public struct Node: Sendable, Identifiable {
        public let id: Int
        public let role: String
        public let subrole: String?
        public let title: String?
        public let frame: CGRect?
        public let actions: [String]
        public let decision: Decision
        public var children: [Node]?
    }

    public struct Report: Sendable {
        public let root: Node?
        public let counts: [Decision: Int]
        public let nodes: Int
        public let truncated: Bool
        public let duration: Duration
    }

    /// Run on the app's AX queue.
    public static func inspect(pid: pid_t, visibleArea: CGRect, maxNodes: Int = 2_000, maxDepth: Int = 16) -> Report {
        let start = ContinuousClock.now
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.15)
        var counts: [Decision: Int] = [:]
        var visited = 0
        var truncated = false

        func visit(_ element: AXElement, depth: Int, clip: CGRect, insideLabel: Bool) -> Node? {
            guard visited < maxNodes else {
                truncated = true
                return nil
            }
            visited += 1
            let values = element.values([
                "AXRole", "AXSubrole", "AXPosition", "AXSize", "AXTitle", "AXDescription", "AXEnabled",
            ])
            guard let role = values[0] as? String else { return nil }
            let frame = TreeWalker.frameFrom(position: values[2], size: values[3])
            let title = TreeWalker.nonEmpty(values[4] as? String) ?? TreeWalker.nonEmpty(values[5] as? String)
            let enabled = (values[6] as? Bool) ?? true
            let actions = element.actionNames()
            let isProbed = Actionability.probedRoles.contains(role)
            let actionable = Actionability.isActionable(role: role, actions: isProbed ? actions : nil)

            let decision: Decision
            let visible = frame.map { $0.intersection(clip) }
            if let frame, !frame.isEmpty, !frame.intersects(clip) {
                decision = .offScreen
            } else if isProbed && insideLabel {
                decision = .insideLabel
            } else if !actionable {
                decision = Actionability.leafRoles.contains(role) || isProbed ? .notClickable : .container
            } else if !enabled {
                decision = .disabled
            } else if let visible, visible.isNull || visible.width < 4 || visible.height < 4 {
                decision = .tooSmall
            } else {
                decision = .labelled
            }
            counts[decision, default: 0] += 1

            var node = Node(
                id: visited, role: role, subrole: values[1] as? String, title: title, frame: frame, actions: actions,
                decision: decision, children: nil)
            guard depth < maxDepth, decision != .offScreen, !Actionability.leafRoles.contains(role) else { return node }
            var childClip = clip
            if role == "AXScrollArea" || role == "AXWindow", let frame, !frame.isEmpty {
                childClip = clip.intersection(frame)
            }
            let kids = element.elements("AXChildren").compactMap {
                visit($0, depth: depth + 1, clip: childClip, insideLabel: insideLabel || decision == .labelled)
            }
            node.children = kids.isEmpty ? nil : kids
            return node
        }

        let root = (app.element("AXFocusedWindow") ?? app.element("AXMainWindow")).flatMap {
            visit($0, depth: 0, clip: visibleArea, insideLabel: false)
        }
        return Report(
            root: root, counts: counts, nodes: visited, truncated: truncated, duration: ContinuousClock.now - start)
    }
}
