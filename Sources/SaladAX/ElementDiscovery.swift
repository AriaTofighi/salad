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

    /// - Parameter visibleArea: The union of all screens, in AX coordinates.
    public func discover(pid: pid_t, visibleArea: CGRect) async -> Result {
        await pool.run(pid: pid) {
            Self.discoverSync(pid: pid, visibleArea: visibleArea)
        }
    }

    static func discoverSync(pid: pid_t, visibleArea: CGRect) -> Result {
        let start = ContinuousClock.now
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.15)

        var walk = TreeWalker.Result()
        let scope: Scope

        // An open menu takes over the screen's attention: label only the menu.
        let menus = openMenus(of: app)
        if !menus.isEmpty {
            scope = .openMenu
            for menu in menus {
                TreeWalker.walk(root: menu, clip: visibleArea, into: &walk)
            }
        } else if let window = app.element("AXFocusedWindow") ?? app.element("AXMainWindow") {
            scope = .focusedWindow
            TreeWalker.walk(root: window, clip: visibleArea, into: &walk)
        } else {
            scope = .nothing
        }

        let elements = Deduplicator.readingOrder(Deduplicator.deduplicate(walk.elements))
        return Result(
            pid: pid, elements: elements, nodesVisited: walk.nodesVisited, hitNodeLimit: walk.hitNodeLimit,
            scope: scope, duration: ContinuousClock.now - start)
    }

    /// Context menus show up as `AXMenu` children of the app; menu bar menus hang off the
    /// selected `AXMenuBarItem`.
    private static func openMenus(of app: AXElement) -> [AXElement] {
        var menus = app.elements("AXChildren").filter { $0.string("AXRole") == "AXMenu" }
        if menus.isEmpty, let menuBar = app.element("AXMenuBar") {
            for item in menuBar.elements("AXChildren") where item.bool("AXSelected") == true {
                menus += item.elements("AXChildren").filter { $0.string("AXRole") == "AXMenu" }
            }
        }
        return menus
    }
}
