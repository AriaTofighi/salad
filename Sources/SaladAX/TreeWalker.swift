// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import CoreGraphics
import SaladKit

/// Walks an accessibility subtree and collects actionable, visible elements (PLAN.md §4.3).
/// Synchronous: run it on an `AXWorkerPool` queue.
///
/// Native UI is walked node by node ("Exhaustive walker"). Web content (`AXWebArea`, in
/// browsers and Electron apps) is either walked the same way or, in `.fast` mode, queried with
/// `AXUIElementsForSearchPredicate`, which returns every link, button and field in a few IPC
/// round trips instead of one per node ("Fast query").
public enum TreeWalker {
    public struct Limits: Sendable {
        public var maxDepth = 60
        public var maxNodes = 8_000
        public init() {}
    }

    public struct Options: Sendable {
        /// Also read help, placeholder, identifier and inner text (for search).
        public var collectText = false
        public var webDetection = DetectionMode.fast
        public var limits = Limits()
        public init(collectText: Bool = false, webDetection: DetectionMode = .fast) {
            self.collectText = collectText
            self.webDetection = webDetection
        }
    }

    public struct Result: Sendable {
        public var elements: [UIElementSnapshot] = []
        public var nodesVisited = 0
        public var hitNodeLimit = false
        /// Web areas answered by the fast query, and ones that fell back to walking.
        public var webAreasQueried = 0
        public var webAreasWalked = 0
    }

    /// Attributes read for every node in one batched call.
    private static let batch = [
        "AXRole", "AXSubrole", "AXPosition", "AXSize", "AXTitle", "AXDescription", "AXEnabled", "AXIdentifier",
    ]

    /// Extra attributes read only for labelled elements when text is collected.
    private static let textBatch = ["AXHelp", "AXPlaceholderValue", "AXRoleDescription"]

    /// How many ancestor roles go into an element's signature.
    static let signatureAncestors = 5

    /// Roles the scroll-area search never descends into: controls hold no scroll areas.
    static let scrollSearchLeafRoles: Set<String> =
        Actionability.leafRoles.union(["AXRow", "AXCell", "AXMenuBar", "AXToolbar"])

    /// Smallest visible area (in points) worth a label.
    private static let minimumVisibleSide: CGFloat = 4

    /// What the fast web query asks for. Each key is its own query, because not every engine
    /// accepts a list of keys in one predicate.
    static let webSearchKeys = [
        "AXLinkSearchKey", "AXButtonSearchKey", "AXControlSearchKey", "AXTextFieldSearchKey", "AXCheckBoxSearchKey",
    ]

    /// Most results per web query.
    static let webResultsLimit = 1_500

    /// - Parameters:
    ///   - root: A window, sheet or open menu.
    ///   - clip: The visible area in AX coordinates, usually the union of all screens.
    public static func walk(root: AXElement, clip: CGRect, options: Options = Options(), into result: inout Result) {
        // `owner`: index in `result.elements` of the nearest labelled ancestor (e.g. a sidebar
        // row). Probed roles (text, images, groups) inside it are part of that control, not
        // separate targets, and their text describes it.
        // `ancestry`: the roles of the last few ancestors, for stable-label signatures.
        var stack: [(element: AXElement, depth: Int, clip: CGRect, owner: Int?, ancestry: [String])] = [
            (root, 0, clip, nil, [])
        ]

        while let (element, depth, parentClip, owner, ancestry) = stack.popLast() {
            guard result.nodesVisited < options.limits.maxNodes else {
                result.hitNodeLimit = true
                return
            }
            result.nodesVisited += 1

            guard let node = Node(element) else { continue }

            // Prune subtrees that are entirely off screen or scrolled out of view. A missing or
            // empty frame isn't trusted for pruning (some containers report zero size), except for
            // menus: an unopened submenu reports an empty frame and must not be walked.
            if let frame = node.frame, !frame.isEmpty, !frame.intersects(parentClip) { continue }
            if node.role == "AXMenu", node.frame?.isEmpty ?? true { continue }

            // Text inside a labelled control describes that control.
            if options.collectText, let owner, node.role == "AXStaticText" {
                if let words = node.title ?? node.description ?? nonEmpty(element.string("AXValue")) {
                    result.elements[owner].text.appendContent(words)
                }
            }

            let labelled = consider(
                node, depth: depth, clip: parentClip, insideLabel: owner != nil, ancestry: ancestry, options: options,
                into: &result)

            // Web content: the fast query replaces walking it.
            if node.role == "AXWebArea", options.webDetection == .fast {
                if queryWeb(
                    node, depth: depth, clip: parentClip, ancestry: ancestry + [node.role], options: options,
                    into: &result)
                {
                    result.webAreasQueried += 1
                    continue
                }
                result.webAreasWalked += 1
            }

            guard depth < options.limits.maxDepth, !Actionability.leafRoles.contains(node.role) else { continue }

            // Scroll areas and windows clip what's inside them.
            var childClip = parentClip
            if node.role == "AXScrollArea" || node.role == "AXWindow", let frame = node.frame, !frame.isEmpty {
                childClip = parentClip.intersection(frame)
                if childClip.isNull { continue }
            }

            // Push in reverse so children are visited in their natural order.
            let childAncestry = Array((ancestry + [node.role]).suffix(signatureAncestors))
            for child in children(of: element, role: node.role).reversed() {
                stack.append((child, depth + 1, childClip, labelled ?? owner, childAncestry))
            }
        }
    }

    // MARK: Nodes

    /// The batched attributes of one element.
    struct Node {
        let element: AXElement
        let role: String
        let subrole: String?
        let frame: CGRect?
        let title: String?
        let description: String?
        let enabled: Bool
        let identifier: String?

        init?(_ element: AXElement) {
            let values = element.values(TreeWalker.batch)
            guard let role = values[0] as? String else { return nil }
            self.element = element
            self.role = role
            subrole = values[1] as? String
            frame = TreeWalker.frameFrom(position: values[2], size: values[3])
            title = TreeWalker.nonEmpty(values[4] as? String)
            description = TreeWalker.nonEmpty(values[5] as? String)
            enabled = (values[6] as? Bool) ?? true
            identifier = TreeWalker.nonEmpty(values[7] as? String)
        }
    }

    /// Adds `node` to the results if it's actionable and visible.
    /// - Returns: Its index in `result.elements`, or `nil` if it wasn't added.
    private static func consider(
        _ node: Node, depth: Int, clip: CGRect, insideLabel: Bool, ancestry: [String], options: Options,
        into result: inout Result
    ) -> Int? {
        let isProbed = Actionability.probedRoles.contains(node.role)
        guard node.enabled, !(isProbed && insideLabel), let frame = node.frame else { return nil }
        let visible = frame.intersection(clip)
        guard !visible.isNull, visible.width >= minimumVisibleSide, visible.height >= minimumVisibleSide else {
            return nil
        }

        let actions: [String]? = isProbed ? node.element.actionNames() : nil
        guard Actionability.isActionable(role: node.role, actions: actions) else { return nil }

        var text = ElementText(title: node.title, description: node.description, identifier: node.identifier)
        if options.collectText {
            let extra = node.element.values(textBatch)
            text.help = nonEmpty(extra[0] as? String)
            text.placeholder = nonEmpty(extra[1] as? String)
            text.roleDescription = nonEmpty(extra[2] as? String)
            if node.role == "AXStaticText", node.title == nil, node.description == nil {
                text.content = nonEmpty(node.element.string("AXValue")).map { String($0.prefix(160)) }
            } else if node.title == nil, node.description == nil, Actionability.leafRoles.contains(node.role) {
                // Buttons and links often carry their words in a child text element, which the
                // walker never visits because it stops at leaf roles.
                for child in node.element.elements("AXChildren").prefix(3) {
                    if let words = nonEmpty(child.string("AXValue")) ?? nonEmpty(child.string("AXTitle")) {
                        text.appendContent(words)
                    }
                }
            }
        }

        result.elements.append(
            UIElementSnapshot(
                element: node.element, role: node.role, subrole: node.subrole, text: text, frame: visible,
                canPress: Actionability.prefersPress(role: node.role, actions: actions), depth: depth,
                signature: ElementSignature.make(
                    ancestry: ancestry, role: node.role, subrole: node.subrole, identifier: node.identifier,
                    name: node.title ?? node.description)))
        return result.elements.count - 1
    }

    // MARK: Web

    /// Runs the fast predicate query on a web area.
    /// - Returns: `false` if the engine doesn't support it, so the caller walks instead.
    private static func queryWeb(
        _ webArea: Node, depth: Int, clip: CGRect, ancestry: [String], options: Options, into result: inout Result
    ) -> Bool {
        var webClip = clip
        if let frame = webArea.frame, !frame.isEmpty { webClip = clip.intersection(frame) }
        guard !webClip.isNull else { return true }  // off screen: nothing to find, nothing to walk

        // A big page can take a while to answer; allow it more than the usual timeout.
        webArea.element.setMessagingTimeout(1.0)
        var seen = Set<AXElement>()
        var answered = false
        for key in webSearchKeys {
            guard let found = search(webArea.element, key: key) else { continue }
            answered = true
            for element in found where seen.insert(element).inserted {
                result.nodesVisited += 1
                guard let node = Node(element) else { continue }
                _ = consider(
                    node, depth: depth + 1, clip: webClip, insideLabel: false, ancestry: ancestry, options: options,
                    into: &result)
            }
        }
        return answered
    }

    /// One `AXUIElementsForSearchPredicate` query. `nil` if the engine refused it.
    static func search(_ webArea: AXElement, key: String) -> [AXElement]? {
        let criteria: [String: Any] = [
            "AXSearchKey": key,
            "AXVisibleOnly": true,
            "AXResultsLimit": webResultsLimit,
            "AXDirection": "AXDirectionNext",
            "AXImmediateDescendantsOnly": false,
        ]
        var value: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            webArea.ref, "AXUIElementsForSearchPredicate" as CFString, criteria as CFDictionary, &value)
        guard status == .success else { return nil }
        return AXDecode.elements(value)
    }

    // MARK: Helpers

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

    static func frameFrom(position: CFTypeRef?, size: CFTypeRef?) -> CGRect? {
        guard let origin = AXDecode.point(position), let size = AXDecode.size(size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func nonEmpty(_ string: String?) -> String? {
        guard let string, !string.isEmpty else { return nil }
        return string
    }
}
