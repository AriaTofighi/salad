// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladAX
import SaladActions
import SaladInput
import SaladKit
import SaladOverlay
import SaladUI
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permission = AccessibilityPermission()
    private let pool = AXWorkerPool()
    private lazy var discovery = ElementDiscovery(pool: pool)
    private let profiles = AppProfiles.loadBundled()
    private lazy var enabler = AccessibilityEnabler(pool: pool)
    private var workspaceObservers: [NSObjectProtocol] = []

    private var keyTap: KeyTap?
    private var modes: ModeController?
    private var statusItem: StatusItemController?
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.info("Salad \(AppInfo.version, privacy: .public) (\(AppInfo.build, privacy: .public)) launched")

        if let bundleID = Benchmark.requestedDump {
            Task {
                await Benchmark.dump(bundleID: bundleID, pool: pool)
                NSApp.terminate(nil)
            }
            return
        }
        if let bundleIDs = Benchmark.requestedBundleIDs {
            Task {
                await Benchmark.run(bundleIDs: bundleIDs, discovery: discovery, pool: pool)
                NSApp.terminate(nil)
            }
            return
        }

        if !AppInfo.isBundled {
            Log.app.warning("Running outside an .app bundle; Accessibility permission will not stick. Use `make run`.")
        }

        statusItem = StatusItemController(
            permission: permission,
            showOnboarding: { [weak self] in self?.showOnboarding() }
        )
        permission.onChange = { [weak self] granted in
            self?.statusItem?.refresh()
            if granted { self?.startInput() }
        }

        setUpLabelMode()
        if permission.isGranted {
            startInput()
        } else {
            showOnboarding()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permission.stopMonitoring()
        enabler.restoreAll()
    }

    // MARK: Input and modes

    private func setUpLabelMode() {
        // The tap hands keys over on its own thread; modes live on the main actor.
        let tap = KeyTap { key in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    (NSApp.delegate as? AppDelegate)?.modes?.handle(key)
                }
            }
        }
        keyTap = tap

        modes = ModeController(
            keyTap: tap, layout: KeyboardLayout(), discovery: discovery, overlay: OverlayController(),
            clicker: Clicker(pool: pool), scrollFinder: ScrollAreaFinder(pool: pool), scroller: Scroller(pool: pool),
            profiles: profiles, enabler: enabler,
            canStart: { [weak self] in self?.ensureReady() ?? false })

        let registered = HotKeyCenter.shared.register(.shiftCommandSpace) { [weak self] in
            self?.modes?.toggle()
        }
        if registered == nil {
            Log.app.error("⇧⌘Space is already taken by another app; label mode has no shortcut")
        }
    }

    /// Switches on Chromium and Electron apps' accessibility as soon as they become active, so
    /// the first hotkey press there already finds everything (PLAN.md §4.3, "Warm-up").
    private func startWarmUp() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { if let app { self?.warmUp(app) } }
            })
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
                [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    guard let self, let pid = app?.processIdentifier else { return }
                    self.enabler.forget(pid: pid)
                    self.pool.forget(pid: pid)
                }
            })
        // Chromium browsers can take over a second to build their tree the first time, so start
        // them now. Other apps are warmed up when they become active: an app with accessibility
        // on keeps its tree up to date, which costs a little CPU, so it's only done for apps in use.
        if let front = NSWorkspace.shared.frontmostApplication { warmUp(front) }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if profiles.profile(for: app).engine == .chromium { warmUp(app) }
        }
    }

    private func warmUp(_ app: NSRunningApplication) {
        guard permission.isGranted, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        enabler.prepare(pid: app.processIdentifier, profile: profiles.profile(for: app))
    }

    /// Starts the key tap once Accessibility access exists.
    private func startInput() {
        startWarmUp()
        guard let keyTap, !keyTap.isRunning else { return }
        if !keyTap.start() {
            // Trusted but no tap: usually a stale permission entry from an older signature.
            Log.app.error("Accessibility looks granted but the key tap failed; the permission entry may be stale")
        }
    }

    /// Checked on every activation, so a revoked permission sends the user back to onboarding.
    private func ensureReady() -> Bool {
        permission.refresh()
        if permission.isGranted { startInput() }
        guard permission.isGranted, keyTap?.isRunning == true else {
            showOnboarding()
            return false
        }
        return true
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
        // Stop polling once the user is done with onboarding; activation re-checks anyway.
        permission.stopMonitoring()
    }
}
