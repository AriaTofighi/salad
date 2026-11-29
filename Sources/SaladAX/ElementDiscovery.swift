// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import SaladKit

/// Finds the labelable elements of an app (PLAN.md §4.3). Phase 1 covers native apps through
/// the exhaustive walker; the fast web query arrives in Phase 4.
public final class ElementDiscovery: Sendable {
    public struct Result: Sendable {
        public let pid: pid_t
        public let elements: [UIElementSnapshot]
        public let nodesVisited: Int
        public let hitNodeLimit: Bool
        public let scope: Scope
        /// The walked window's frame (AX coordinates), for placing panels near it.
        public let windowFrame: CGRect?
        /// The walked window's window-server id, for vision capture.
        public let windowID: CGWindowID?
        public let webAreasQueried: Int
        public let webAreasWalked: Int
        public let duration: Duration
    }

    /// What was walked.
    public enum Scope: String, Sendable {
        case openMenu = "open menu"
        case focusedWindow = "focused window"
        case nothing = "nothing (no window)"
    }

    private let pool: AXWorkerPool

    public init(pool: AXWorkerPool) {
        self.pool = pool
    }

    /// - Parameters:
    ///   - visibleArea: The union of all screens, in AX coordinates.
    ///   - collectText: Read the extra text search needs. Label mode leaves it off.
    ///   - webDetection: How to find elements in web content (from the app's profile).
    public func discover(
        pid: pid_t, visibleArea: CGRect, collectText: Bool = false, webDetection: DetectionMode = .fast
    ) async -> Result {
        let options = TreeWalker.Options(collectText: collectText, webDetection: webDetection)
        return await pool.run(pid: pid) {
            Self.discoverSync(pid: pid, visibleArea: visibleArea, options: options)
        }
    }

    static func discoverSync(pid: pid_t, visibleArea: CGRect, options: TreeWalker.Options) -> Result {
        let start = ContinuousClock.now
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.15)

        var walk = TreeWalker.Result()
        let scope: Scope
        var windowFrame: CGRect?
        var windowID: CGWindowID?

        // An open menu takes over the screen's attention: label only the menu.
        let menus = openMenus(of: app)
        if !menus.isEmpty {
            scope = .openMenu
            for menu in menus {
                TreeWalker.walk(root: menu, clip: visibleArea, options: options, into: &walk)
            }
        } else if let window = app.element("AXFocusedWindow") ?? app.element("AXMainWindow") {
            scope = .focusedWindow
            windowID = WindowID.of(window)
            let frame = window.values(["AXPosition", "AXSize"])
            if let origin = AXDecode.point(frame[0]), let size = AXDecode.size(frame[1]) {
                windowFrame = CGRect(origin: origin, size: size)
            }
            TreeWalker.walk(root: window, clip: visibleArea, options: options, into: &walk)
        } else {
            scope = .nothing
        }

        let elements = Deduplicator.readingOrder(Deduplicator.deduplicate(walk.elements))
        return Result(
            pid: pid, elements: elements, nodesVisited: walk.nodesVisited, hitNodeLimit: walk.hitNodeLimit,
            scope: scope, windowFrame: windowFrame, windowID: windowID, webAreasQueried: walk.webAreasQueried,
            webAreasWalked: walk.webAreasWalked, duration: ContinuousClock.now - start)
    }

    /// Context menus show up as `AXMenu` children of the app, pop-up button menus through the
    /// focused element, and menu bar menus hang off the selected `AXMenuBarItem`.
    private static func openMenus(of app: AXElement) -> [AXElement] {
        var menus = app.elements("AXChildren").filter { $0.string("AXRole") == "AXMenu" }
        // A pop-up button's menu hangs off the button, not the app; it has keyboard focus while open.
        if menus.isEmpty, let focused = app.element("AXFocusedUIElement") {
            switch focused.string("AXRole") {
            case "AXMenu": menus = [focused]
            case "AXMenuItem": if let menu = focused.element("AXParent") { menus = [menu] }
            default: break
            }
        }
        if menus.isEmpty, let menuBar = app.element("AXMenuBar") {
            for item in menuBar.elements("AXChildren") where item.bool("AXSelected") == true {
                menus += item.elements("AXChildren").filter { $0.string("AXRole") == "AXMenu" }
            }
        }
        return menus
    }
}
