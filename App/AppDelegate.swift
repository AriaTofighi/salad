// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladKit
import SaladUI
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permission = AccessibilityPermission()
    private var statusItem: StatusItemController?
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.info("Salad \(AppInfo.version, privacy: .public) (\(AppInfo.build, privacy: .public)) launched")
        if !AppInfo.isBundled {
            Log.app.warning("Running outside an .app bundle; Accessibility permission will not stick. Use `make run`.")
        }

        statusItem = StatusItemController(
            permission: permission,
            showOnboarding: { [weak self] in self?.showOnboarding() }
        )
        permission.onChange = { [weak self] _ in self?.statusItem?.refresh() }

        if !permission.isGranted {
            showOnboarding()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permission.stopMonitoring()
    }

    // MARK: Onboarding

    private func showOnboarding() {
        permission.startMonitoring()

        if onboardingWindow == nil {
            let view = AccessibilityStepView(permission: permission) { [weak self] in
                self?.onboardingWindow?.close()
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Welcome to Salad"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            onboardingWindow = window
        }

        onboardingWindow?.center()
        onboardingWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // Stop polling once the user is done with onboarding; the menu re-checks on open.
        permission.stopMonitoring()
    }
}
