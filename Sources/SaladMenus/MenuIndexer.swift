// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SaladAX
import SaladKit

/// One command from an app's menu bar (PLAN.md §4.12).
public struct MenuCommand: Sendable {
    public let element: AXElement
    /// e.g. ["File", "Export", "PDF…"]
    public let path: [String]
    public let shortcut: String?
    /// As last reported by the app. Apps re-check this only when a menu opens, so it can be stale.
    public let isEnabled: Bool

    public var title: String { path.last ?? "" }
}

/// Reads every command in an app's menu bar without opening a menu (PLAN.md §4.12).
///
/// Reading a menu's items can make the app build that menu on its main thread. For huge,
/// dynamic menus (Bookmarks, History, Open Recent, Services) that can freeze it for seconds,
/// so the walk is bounded: a depth limit, a cap per menu, a time budget, and a skip-list.
public enum MenuIndexer {
    public struct Limits: Sendable {
        public var depth = 4
        public var itemsPerMenu = 100
        public var budget = Duration.milliseconds(300)
        public init() {}
    }

    public struct Result: Sendable {
        public let commands: [MenuCommand]
        /// The time budget ran out before every menu was read.
        public let partial: Bool
        public let duration: Duration
    }

    /// Submenus that apps fill in on the fly, often with hundreds of entries.
    public static let dynamicSubmenus: Set<String> = [
        "Services", "Open Recent", "History", "Bookmarks", "Recent Items", "Recent Folders", "Recently Closed",
        "Open With",
    ]

    /// Run on the app's AX queue.
    public static func index(pid: pid_t, limits: Limits = Limits()) -> Result {
        let start = ContinuousClock.now
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.15)
        var commands: [MenuCommand] = []
        var partial = false

        guard let menuBar = app.element("AXMenuBar") else {
            return Result(commands: [], partial: false, duration: ContinuousClock.now - start)
        }

        func overBudget() -> Bool {
            if ContinuousClock.now - start > limits.budget { partial = true }
            return partial
        }

        func walk(menu: AXElement, path: [String], depth: Int) {
            for item in menu.elements("AXChildren").prefix(limits.itemsPerMenu) {
                if overBudget() { return }
                let values = item.values([
                    "AXTitle", "AXEnabled", "AXMenuItemCmdChar", "AXMenuItemCmdModifiers", "AXMenuItemCmdVirtualKey",
                ])
                guard let title = values[0] as? String, !title.isEmpty else { continue }  // separators
                let submenu = item.elements("AXChildren").first
                if let submenu {
                    guard depth < limits.depth, !dynamicSubmenus.contains(title) else { continue }
                    walk(menu: submenu, path: path + [title], depth: depth + 1)
                } else {
                    commands.append(
                        MenuCommand(
                            element: item, path: path + [title],
                            shortcut: shortcut(
                                character: values[2] as? String, modifiers: (values[3] as? NSNumber)?.intValue,
                                virtualKey: (values[4] as? NSNumber)?.intValue),
                            isEnabled: (values[1] as? Bool) ?? true))
                }
            }
        }

        for barItem in menuBar.elements("AXChildren") {
            if overBudget() { break }
            guard let title = barItem.string("AXTitle"), !title.isEmpty, let menu = barItem.elements("AXChildren").first
            else { continue }
            walk(menu: menu, path: [title], depth: 1)
        }
        return Result(commands: commands, partial: partial, duration: ContinuousClock.now - start)
    }

    /// Formats a menu item's shortcut. Modifier bits: 1 ⇧, 2 ⌥, 4 ⌃, 8 means no ⌘.
    public static func shortcut(character: String?, modifiers: Int?, virtualKey: Int?) -> String? {
        let key: String
        if let character, !character.isEmpty, character != "\u{7F}" {
            key = character.uppercased()
        } else if let virtualKey, let name = KeyNames.special[UInt16(virtualKey)] {
            key = name
        } else {
            return nil
        }
        let bits = modifiers ?? 0
        var symbols = ""
        if bits & 4 != 0 { symbols += "⌃" }
        if bits & 2 != 0 { symbols += "⌥" }
        if bits & 1 != 0 { symbols += "⇧" }
        if bits & 8 == 0 { symbols += "⌘" }
        return symbols + key
    }
}
