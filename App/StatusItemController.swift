// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladInput
import SaladKit

/// The menu bar icon and its menu (PLAN.md F20).
///
/// The icon shows Salad's state: ready, paused, missing Accessibility access, or blocked by
/// Secure Input (with the app responsible named in the menu).
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    struct Actions {
        let trigger: (ModeController.Kind) -> Void
        let showSettings: () -> Void
        let showOnboarding: () -> Void
        let togglePause: () -> Void
        let isPaused: () -> Bool
        let shortcutName: (ModeController.Kind) -> String?
        let checkForUpdates: () -> Void
        let updatesAvailable: () -> Bool
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let permission: AccessibilityPermission
    private let actions: Actions
    private var secureInputTimer: Timer?

    init(permission: AccessibilityPermission, actions: Actions) {
        self.permission = permission
        self.actions = actions
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refresh()
        // Secure Input comes and goes as password fields gain focus; check it cheaply.
        secureInputTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private enum Status {
        case ready, paused, needsPermission, secureInput
    }

    private var status: Status {
        if !permission.isGranted { return .needsPermission }
        if actions.isPaused() { return .paused }
        if SecureInput.isEnabled { return .secureInput }
        return .ready
    }

    /// Shows or hides the icon (Settings → General). Hidden, it costs no menu bar space; Settings
    /// is still a relaunch away.
    func setShown(_ shown: Bool) {
        item.isVisible = shown
    }

    /// Updates the icon to match the current state.
    func refresh() {
        let (symbol, description): (String?, String) =
            switch status {
            case .ready: (nil, "Salad")
            case .paused: (nil, "Salad is paused")
            case .needsPermission: ("exclamationmark.triangle", "Salad needs Accessibility access")
            case .secureInput: ("lock.fill", "Secure Input is on")
            }
        guard item.button?.toolTip != description else { return }
        let image =
            symbol.map { NSImage(systemSymbolName: $0, accessibilityDescription: description) }
            ?? Self.sprout(filled: status == .ready, description: description)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = description
    }

    /// The menu bar version of the app icon: two leaves opening from one point. The leaves are
    /// outlined while Salad is paused.
    private static func sprout(filled: Bool, description: String) -> NSImage {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { rect in
            let side: CGFloat = filled ? 8 : 7.4
            let root = CGPoint(x: rect.midX, y: rect.midY - side / 2)
            let path = NSBezierPath()
            for direction: CGFloat in [1, -1] {
                // Each leaf is two quarter circles meeting at the root and at its tip.
                let tip = CGPoint(x: root.x + direction * side, y: root.y + side)
                path.move(to: root)
                path.appendArc(
                    withCenter: CGPoint(x: tip.x, y: root.y), radius: side,
                    startAngle: direction > 0 ? 180 : 0, endAngle: 90, clockwise: direction > 0)
                path.appendArc(
                    withCenter: CGPoint(x: root.x, y: tip.y), radius: side,
                    startAngle: direction > 0 ? 0 : 180, endAngle: 270, clockwise: direction > 0)
                path.close()
            }
            NSColor.black.set()
            if filled {
                path.fill()
            } else {
                path.lineWidth = 1.2
                path.stroke()
            }
            return true
        }
        image.accessibilityDescription = description
        return image
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        permission.refresh()
        refresh()
        menu.removeAllItems()

        let header = NSMenuItem(title: "Salad \(AppInfo.version)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        switch status {
        case .needsPermission:
            menu.addItem(item("Set Up Accessibility Access…", #selector(openOnboarding)))
        case .secureInput:
            let owner = SecureInput.ownerPID.flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName }
            let note = NSMenuItem(
                title: "Secure Input is on\(owner.map { " (\($0))" } ?? "")", action: nil, keyEquivalent: "")
            note.isEnabled = false
            note.toolTip = "A password field or app is keeping keys private. Salad still works, through its own window."
            menu.addItem(note)
        case .ready, .paused:
            break
        }

        menu.addItem(.separator())
        menu.addItem(modeItem("Show Labels", .labels))
        menu.addItem(modeItem("Search Controls", .search))
        menu.addItem(modeItem("Scroll", .scroll))
        menu.addItem(modeItem("Search Menus", .palette))
        menu.addItem(modeItem("Grid", .grid))
        menu.addItem(.separator())
        let pause = item(actions.isPaused() ? "Resume Salad" : "Pause Salad", #selector(togglePause))
        menu.addItem(pause)
        if actions.updatesAvailable() {
            menu.addItem(item("Check for Updates…", #selector(checkForUpdates)))
        }
        let settings = item("Settings…", #selector(openSettings))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: "Quit Salad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func modeItem(_ title: String, _ kind: ModeController.Kind) -> NSMenuItem {
        let shortcut = actions.shortcutName(kind)
        let item = item(shortcut.map { "\(title)    \($0)" } ?? title, #selector(startMode(_:)))
        item.representedObject = kind.rawValue
        item.isEnabled = status != .needsPermission
        return item
    }

    @objc private func startMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = ModeController.Kind(rawValue: raw) else {
            return
        }
        // Let the menu close first, so the app underneath is the one labelled.
        DispatchQueue.main.async { [actions] in actions.trigger(kind) }
    }

    @objc private func openSettings() { actions.showSettings() }
    @objc private func checkForUpdates() { actions.checkForUpdates() }
    @objc private func openOnboarding() { actions.showOnboarding() }
    @objc private func togglePause() { actions.togglePause() }
}
