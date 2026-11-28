// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Walks an accessibility subtree and collects actionable, visible elements (PLAN.md §4.3,
/// "Exhaustive walker"). Synchronous: run it on an `AXWorkerPool` queue.
public enum TreeWalker {
    public struct Limits: Sendable {
        public var maxDepth = 60
        public var maxNodes = 8_000
        public init() {}
    }

    public struct Result: Sendable {
        public var elements: [UIElementSnapshot] = []
        public var nodesVisited = 0
        public var hitNodeLimit = false
    }

    /// Attributes read for every node in one batched call.
    private static let batch = ["AXRole", "AXSubrole", "AXPosition", "AXSize", "AXTitle", "AXDescription", "AXEnabled"]

    /// Smallest visible area (in points) worth a label.
    private static let minimumVisibleSide: CGFloat = 4

    /// - Parameters:
    ///   - root: A window, sheet or open menu.
    ///   - clip: The visible area in AX coordinates, usually the union of all screens.
    public static func walk(root: AXElement, clip: CGRect, limits: Limits = Limits(), into result: inout Result) {
        // `insideLabel`: an ancestor already got a label (e.g. a sidebar row). Probed roles
        // (text, images, groups) inside it are part of that control, not separate targets.
        var stack: [(element: AXElement, depth: Int, clip: CGRect, insideLabel: Bool)] = [(root, 0, clip, false)]

        while let (element, depth, parentClip, insideLabel) = stack.popLast() {
            guard result.nodesVisited < limits.maxNodes else {
                result.hitNodeLimit = true
                return
            }
            result.nodesVisited += 1

            let values = element.values(batch)
            guard let role = values[0] as? String else { continue }
            let subrole = values[1] as? String
            let frame = frameFrom(position: values[2], size: values[3])
            let title = nonEmpty(values[4] as? String) ?? nonEmpty(values[5] as? String)
            let enabled = (values[6] as? Bool) ?? true

            // Prune subtrees that are entirely off screen or scrolled out of view. A missing or
            // empty frame isn't trusted for pruning (some containers report zero size), except for
            // menus: an unopened submenu reports an empty frame and must not be walked.
            if let frame, !frame.isEmpty, !frame.intersects(parentClip) { continue }
            if role == "AXMenu", frame?.isEmpty ?? true { continue }

            let visible = frame.map { $0.intersection(parentClip) }
            let isProbed = Actionability.probedRoles.contains(role)
            var labelled = false
            if enabled, !(isProbed && insideLabel), let visible, !visible.isNull,
                visible.width >= minimumVisibleSide, visible.height >= minimumVisibleSide
            {
                let actions: [String]? = isProbed ? element.actionNames() : nil
                if Actionability.isActionable(role: role, actions: actions) {
                    labelled = true
                    result.elements.append(
                        UIElementSnapshot(
                            element: element, role: role, subrole: subrole, title: title, frame: visible,
                            canPress: Actionability.prefersPress(role: role, actions: actions), depth: depth))
                }
            }

            guard depth < limits.maxDepth, !Actionability.leafRoles.contains(role) else { continue }

            // Scroll areas and windows clip what's inside them.
            var childClip = parentClip
            if role == "AXScrollArea" || role == "AXWindow", let frame, !frame.isEmpty {
                childClip = parentClip.intersection(frame)
                if childClip.isNull { continue }
            }

            // Push in reverse so children are visited in their natural order.
            for child in children(of: element, role: role).reversed() {
                stack.append((child, depth + 1, childClip, insideLabel || labelled))
            }
        }
    }

    /// Big tables and lists expose only their on-screen rows through the "visible" attributes,
    /// so we never walk thousands of off-screen rows.
    private static func children(of element: AXElement, role: String) -> [AXElement] {
        switch role {
        case "AXTable", "AXOutline":
            let rows = element.elements("AXVisibleRows")
            guard !rows.isEmpty else { return element.elements("AXChildren") }
            // Never read AXChildren here: on a big table it lists every row, on screen or not.
            // Column header buttons live under AXHeader.
            let header = element.element("AXHeader").map { [$0] } ?? []
            return header + rows
        case "AXList", "AXGrid", "AXBrowser":
            let visible = element.elements("AXVisibleChildren")
            return visible.isEmpty ? element.elements("AXChildren") : visible
        default:
            return element.elements("AXChildren")
        }
    }

    private static func frameFrom(position: CFTypeRef?, size: CFTypeRef?) -> CGRect? {
        guard let origin = AXDecode.point(position), let size = AXDecode.size(size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func nonEmpty(_ string: String?) -> String? {
        guard let string, !string.isEmpty else { return nil }
        return string
    }
}
