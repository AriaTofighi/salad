// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladKit

/// The menu bar icon and its menu (PLAN.md F20). Phase 0 shows permission state,
/// a way back into onboarding, and Quit.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let permission: AccessibilityPermission
    private let showOnboarding: () -> Void

    private let permissionItem = NSMenuItem()
    private let setupItem = NSMenuItem()

    init(permission: AccessibilityPermission, showOnboarding: @escaping () -> Void) {
        self.permission = permission
        self.showOnboarding = showOnboarding
        super.init()
        buildMenu()
        refresh()
    }

    /// Updates the icon and menu to match the current permission state.
    func refresh() {
        let granted = permission.isGranted
        let symbol = granted ? "leaf.fill" : "exclamationmark.triangle"
        let description = granted ? "Salad" : "Salad needs Accessibility access"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = description

        permissionItem.title = granted ? "Accessibility: allowed" : "Accessibility: not allowed"
        setupItem.isHidden = granted
    }

    // MARK: Menu

    private func buildMenu() {
        let menu = NSMenu()
        menu.delegate = self

        let header = NSMenuItem(title: "Salad \(AppInfo.version)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        permissionItem.isEnabled = false
        menu.addItem(permissionItem)

        let shortcut = NSMenuItem(title: "Show labels: ⇧⌘Space", action: nil, keyEquivalent: "")
        shortcut.isEnabled = false
        menu.addItem(shortcut)

        setupItem.title = "Set Up Accessibility Access…"
        setupItem.target = self
        setupItem.action = #selector(openSetup)
        menu.addItem(setupItem)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Salad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)

        item.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        permission.refresh()
        refresh()
    }

    @objc private func openSetup() {
        showOnboarding()
    }
}
