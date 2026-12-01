// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladAX
import SaladActions
import SaladInput
import SaladKit
import SaladOverlay
import SaladSpaces
import SaladUI
import SaladVision
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permission = AccessibilityPermission()
    private let pool = AXWorkerPool()
    private lazy var discovery = ElementDiscovery(pool: pool)
    private let profiles = AppProfiles.loadBundled()
    private lazy var enabler = AccessibilityEnabler(pool: pool)
    private var workspaceObservers: [NSObjectProtocol] = []

    private var settings: SettingsStore?
    private let layout = KeyboardLayout()
    private let recorder = ShortcutRecorder()
    private let stableLabels = StableLabelStore()
    private let stats = StatsStore()
    private let missionControlWatcher = MissionControlWatcher()
    private let spaceSwitcher = SpaceSwitchController()
    private let vision = VisionEngine()
    private let models = ModelStore()
    private lazy var updates = UpdateController()
    private var detectorLoaded: Bool?
    private var keyTap: KeyTap?
    private var router: ShortcutRouter?
    private var modes: ModeController?
    private var statusItem: StatusItemController?
    private var onboardingWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var settingsButtons: WindowButtonPosition?
    private var tourWindow: NSWindow?
    private var inspectorWindow: NSWindow?
    private let tour = OnboardingModel()
    private static let tourCompletedKey = "onboardingCompleted"
    private var isPaused = false
    /// The last app other than Salad that was active, for URL commands that activate Salad.
    private var lastOtherApp: NSRunningApplication?
    private var hyperApplied: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make(settings: #selector(openSettingsFromMenu(_:)))
        Log.app.info("Salad \(AppInfo.version, privacy: .public) (\(AppInfo.build, privacy: .public)) launched")

        if CommandLine.arguments.contains("--watch-mission-control") {
            // Debugging aid: logs the Dock's Mission Control notifications for 10 seconds.
            let watcher = MissionControlWatcher()
            watcher.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                withExtendedLifetime(watcher) { NSApp.terminate(nil) }
            }
            return
        }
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

        setUpModes()
        statusItem = StatusItemController(
            permission: permission,
            actions: .init(
                trigger: { [weak self] kind in self?.modes?.trigger(kind) },
                showSettings: { [weak self] in self?.showSettings() },
                showOnboarding: { [weak self] in self?.showOnboarding() },
                togglePause: { [weak self] in self?.togglePause() },
                isPaused: { [weak self] in self?.isPaused ?? false },
                shortcutName: { [weak self] kind in self?.shortcutName(for: kind) },
                checkForUpdates: { [weak self] in self?.updates.checkForUpdates() },
                updatesAvailable: { [weak self] in self?.updates.isAvailable ?? false }))
        permission.onChange = { [weak self] granted in
            self?.statusItem?.refresh()
            if granted { self?.startInput() }
        }

        // Settings last: applying them touches everything above.
        let store = SettingsStore()
        settings = store
        store.observe { [weak self] settings in self?.apply(settings) }

        if permission.isGranted { startInput() }
        if !UserDefaults.standard.bool(forKey: Self.tourCompletedKey) {
            showTour()
        } else if !permission.isGranted {
            showOnboarding()
        }
    }

    /// Salad → Settings… in the menu bar, and ⌘, in Salad's windows.
    @objc func openSettingsFromMenu(_ sender: Any?) { showSettings() }

    /// Clicking Salad in the Dock (shown only while a window is open) brings its windows back.
    /// Opening Salad again from Spotlight, Finder or Launchpad lands here too, which is how to
    /// reach Settings with the menu bar icon hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let windows = [tourWindow, onboardingWindow, settingsWindow, inspectorWindow].compactMap { $0 }
        if let window = windows.first(where: { $0.isVisible || $0.isMiniaturized }) {
            presentWindow(window)
        } else {
            showSettings()
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        permission.stopMonitoring()
        settings?.saveNow()
        stableLabels.saveNow()
        stats.saveNow()
        enabler.restoreAll()
        // Give Caps Lock back. Salad turns the Hyper key on again at its next launch.
        if hyperApplied == true { HyperKeyMapping.disable() }
    }

    // MARK: URLs

    /// `salad://labels`, `search`, `scroll`, `palette`, `grid`, `settings`, `pause`, `resume`,
    /// `tour` (PLAN.md X7), for Shortcuts, launchers, scripts and the `salad` command.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "salad" {
            handle(command: url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        }
    }

    private func handle(command: String) {
        Log.app.info("URL command: \(command, privacy: .public)")
        let kind: ModeController.Kind? =
            switch command {
            case "labels": .labels
            case "search": .search
            case "scroll": .scroll
            case "palette", "menus": .palette
            case "grid": .grid
            default: nil
            }
        if let kind {
            guard !isPaused else { return }
            // Opening a URL can make Salad the active app; the mode belongs to the app before it.
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier,
                let previous = lastOtherApp, !previous.isTerminated
            {
                previous.activate()
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
                    self?.modes?.trigger(kind)
                }
            } else {
                modes?.trigger(kind)
            }
            return
        }
        switch command {
        case "settings": showSettings()
        case "tour": showTour()
        case "pause": if !isPaused { togglePause() }
        case "resume": if isPaused { togglePause() }
        default: Log.app.notice("Unknown URL command: \(command, privacy: .public)")
        }
    }

    // MARK: Modes and shortcuts

    private func setUpModes() {
        // The tap hands keys and shortcuts over on its own thread; modes live on the main actor.
        let tap = KeyTap(
            onKey: { key in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.modes?.handle(key) }
                }
            },
            onShortcut: { id in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.router?.fire(id) }
                }
            },
            onSpaceSwitch: { toRight in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        (NSApp.delegate as? AppDelegate)?.spaceSwitcher.handle(toRight: toRight)
                    }
                }
            })
        keyTap = tap

        let feedback = Feedback()
        modes = ModeController(
            keyTap: tap, layout: layout, discovery: discovery, overlay: OverlayController(),
            clicker: Clicker(pool: pool), scrollFinder: ScrollAreaFinder(pool: pool), scroller: Scroller(pool: pool),
            profiles: profiles, enabler: enabler, feedback: feedback, stableLabels: stableLabels, stats: stats,
            missionControl: MissionControlDiscovery(pool: pool), vision: vision, pool: pool,
            canStart: { [weak self] in self?.ensureReady() ?? false })

        router = ShortcutRouter(keyTap: tap) { [weak self] action in
            guard let self, !self.isPaused else { return }
            switch action {
            case .labels: self.modes?.trigger(.labels)
            case .search: self.modes?.trigger(.search)
            case .scroll: self.modes?.trigger(.scroll)
            case .palette: self.modes?.trigger(.palette)
            case .grid: self.modes?.trigger(.grid)
            }
        }
        recorder.setRecordingHandler { [weak self] recording in self?.router?.isSuspended = recording }
    }

    private func apply(_ settings: AppSettings) {
        Log.app.info(
            "Settings applied: theme \(settings.appearance.theme.rawValue, privacy: .public), scroll speed \(Int(settings.scrolling.speed), privacy: .public), hyper \(settings.hyperKey.enabled, privacy: .public), \(settings.apps.ignored.count, privacy: .public) ignored apps"
        )
        modes?.apply(settings)
        router?.apply(settings.shortcuts)
        tour.labelShortcutText = shortcutName(for: .labels) ?? "your label shortcut"
        tour.shortcutChoice = Self.shortcutChoice(in: settings)
        tour.labelShortcutConflict = settings.shortcuts.labels.flatMap(ShortcutConflicts.conflict(for:))
        tour.siriMayUseShiftCommandSpace = ShortcutConflicts.siriUsesShiftCommandSpace
        applyVision(settings.vision)
        updateFrontmostIgnored()

        let hyper = settings.hyperKey
        keyTap?.setHyperKey(enabled: hyper.enabled, tapSendsEscape: hyper.tapSendsEscape)
        keyTap?.setInstantSpaces(settings.missionControl.instantSpaceSwitching && InstantSpaceSwitch.isSupported)
        if hyperApplied != hyper.enabled {
            if hyper.enabled {
                HyperKeyMapping.enable()
            } else if hyperApplied == true || HyperKeyMapping.isActive {
                // Also cleans up after a crash that left Caps Lock remapped.
                HyperKeyMapping.disable()
            }
            hyperApplied = hyper.enabled
        }
        statusItem?.setShown(settings.showMenuBarIcon)
        statusItem?.refresh()
    }

    private func shortcutName(for kind: ModeController.Kind) -> String? {
        guard let shortcuts = settings?.settings.shortcuts else { return nil }
        let shortcut: Shortcut? =
            switch kind {
            case .labels: shortcuts.labels
            case .search: shortcuts.search
            case .scroll: shortcuts.scroll
            case .palette: shortcuts.palette
            case .grid: shortcuts.grid
            }
        return shortcut?.displayName(keyName: layout.displayName(for:))
    }

    // MARK: Shortcut choice

    private static let rightCommandTap = Shortcut.modifierTap(key: .rightCommand, double: false)

    /// Which of the tour's options `settings` uses for labels.
    private static func shortcutChoice(in settings: AppSettings) -> OnboardingModel.ShortcutChoice {
        switch settings.shortcuts.labels {
        case Shortcut.shiftCommandSpace: .shiftCommandSpace
        case rightCommandTap: .rightCommandTap
        default: .custom
        }
    }

    /// Applies a preset shortcut picked in the tour.
    private func chooseLabelShortcut(_ choice: OnboardingModel.ShortcutChoice) {
        let shortcut: Shortcut
        switch choice {
        case .shiftCommandSpace: shortcut = .shiftCommandSpace
        case .rightCommandTap: shortcut = Self.rightCommandTap
        case .custom: return  // recorded instead
        }
        settings?.update { $0.shortcuts.labels = shortcut }
    }

    private func togglePause() {
        isPaused.toggle()
        if isPaused { modes?.dismiss(reason: "paused") }
        updateFrontmostIgnored()
        statusItem?.refresh()
    }

    private func updateFrontmostIgnored() {
        let ignored = modes?.isIgnored(NSWorkspace.shared.frontmostApplication) ?? false
        router?.setFrontmostIgnored(isPaused || ignored)
    }

    // MARK: Vision

    /// Loads or unloads the detector to match settings and what's installed.
    private func applyVision(_ settings: AppSettings.Vision) {
        let wanted = settings.enabled && settings.useDetector && models.isInstalled
        guard wanted != detectorLoaded else { return }
        detectorLoaded = wanted
        let url = wanted ? models.compiledModelURL : nil
        Task.detached { [vision] in vision.setDetector(modelURL: url) }
    }

    // MARK: Mission Control

    private var watchingMissionControl = false

    private func startMissionControlWatcher() {
        guard !watchingMissionControl else { return }
        watchingMissionControl = true
        missionControlWatcher.onOpen = { [weak self] in
            guard let self else { return }
            let auto = !self.isPaused && (self.settings?.settings.missionControl.autoActivate ?? false)
            self.modes?.missionControlDidOpen(autoActivate: auto)
        }
        missionControlWatcher.onClose = { [weak self] in self?.modes?.missionControlDidClose() }
        missionControlWatcher.start()
    }

    // MARK: Warm-up

    /// Switches on Chromium and Electron apps' accessibility as soon as they become active, so
    /// the first shortcut press there already finds everything (PLAN.md §4.3, "Warm-up").
    private func startWarmUp() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    self?.updateFrontmostIgnored()
                    if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                        self?.lastOtherApp = app
                    }
                    if let app { self?.warmUp(app) }
                    // Keep the capturable window list fresh, so capture never waits for it.
                    if let self, self.settings?.settings.vision.enabled == true, WindowCapture.hasPermission {
                        Task { [vision = self.vision] in await vision.capture.refresh() }
                    }
                }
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
        guard permission.isGranted, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            !(modes?.isIgnored(app) ?? false)
        else { return }
        enabler.prepare(pid: app.processIdentifier, profile: profiles.profile(for: app))
    }

    /// Starts the key tap once Accessibility access exists.
    private func startInput() {
        startWarmUp()
        startMissionControlWatcher()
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

    // MARK: Windows

    private func showSettings() {
        guard let store = settings else { return }
        if settingsWindow == nil {
            let context = SettingsContext(
                keyName: { [layout] code in layout.displayName(for: code) },
                isLaunchAtLoginEnabled: { SMAppService.mainApp.status == .enabled },
                setLaunchAtLogin: { enabled in
                    do {
                        if enabled {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                    } catch {
                        Log.app.error("Launch at login: \(error.localizedDescription, privacy: .public)")
                    }
                },
                appName: { bundleID in
                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
                        FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "")
                    } ?? bundleID
                },
                version: "\(AppInfo.version) (\(AppInfo.build))",
                showTour: { [weak self] in self?.showTour() },
                isPaused: { [weak self] in self?.isPaused ?? false },
                setPaused: { [weak self] paused in
                    guard let self, paused != self.isPaused else { return }
                    self.togglePause()
                },
                instantSpacesSupported: InstantSpaceSwitch.isSupported,
                modelChanged: { [weak self] in
                    guard let self, let current = self.settings?.settings.vision else { return }
                    self.detectorLoaded = nil
                    self.applyVision(current)
                },
                openInspector: { [weak self] in self?.showInspector() })
            let window = NSWindow(
                contentViewController: NSHostingController(
                    rootView: SettingsView(
                        store: store, stableLabels: stableLabels, stats: stats, models: models, context: context,
                        recorder: recorder)))
            window.title = "Salad Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            // An empty compact toolbar keeps the window buttons in a short title bar. The settings view
            // draws its own taller page title band. A .unified toolbar would draw its scroll-edge line
            // well below that band instead of right under the title.
            window.toolbar = NSToolbar(identifier: "SettingsToolbar")
            window.toolbarStyle = .unifiedCompact
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.setContentSize(CGSize(width: 760, height: 540))
            window.isReleasedWhenClosed = false
            window.delegate = self
            // Level with the page title, which is centered in its band.
            settingsButtons = WindowButtonPosition(window: window, centerFromTop: SettingsView.titleBandHeight / 2)
            settingsWindow = window
        }
        presentWindow(settingsWindow)
    }

    /// The accessibility inspector (PLAN.md X11).
    private func showInspector() {
        if inspectorWindow == nil {
            let view = AXInspectorView(initialApp: lastOtherApp) { [pool] pid in
                let area = ModeController.visibleArea() ?? .infinite
                return await pool.run(pid: pid) { InspectorWalker.inspect(pid: pid, visibleArea: area) }
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Accessibility Inspector"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            inspectorWindow = window
        }
        presentWindow(inspectorWindow)
    }

    /// The welcome tour (PLAN.md §4.15). Shown once; reopened from Settings → General.
    private func showTour() {
        onboardingWindow?.close()
        permission.startMonitoring()
        modes?.allowsOwnWindows = true

        tour.step = .welcome
        tour.chooseShortcut = { [weak self] choice in self?.chooseLabelShortcut(choice) }
        tour.recordShortcut = { [weak self] shortcut in self?.settings?.update { $0.shortcuts.labels = shortcut } }
        tour.openSettings = { [weak self] in self?.showSettings() }
        tour.finish = { [weak self] in self?.tourWindow?.close() }

        // First run where Siri may own ⇧⌘Space: start on the tour's recommended shortcut instead,
        // shown selected on the shortcut step. A shortcut the user already picked is left alone.
        if !UserDefaults.standard.bool(forKey: Self.tourCompletedKey), ShortcutConflicts.siriUsesShiftCommandSpace,
            settings?.settings.shortcuts.labels == .shiftCommandSpace
        {
            chooseLabelShortcut(.rightCommandTap)
        }

        if tourWindow == nil {
            let window = NSWindow(
                contentViewController: NSHostingController(
                    rootView: OnboardingView(model: tour, permission: permission, recorder: recorder)))
            window.title = "Welcome to Salad"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            tourWindow = window
        }
        presentWindow(tourWindow)
    }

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

        presentWindow(onboardingWindow)
    }

    /// Brings Salad and one of its windows to the front.
    private func presentWindow(_ window: NSWindow?) {
        guard let window else { return }
        if !window.isVisible && !window.isMiniaturized { centreExactly(window) }
        // While one of Salad's windows is open, show Salad in the Dock and the app switcher, so
        // the window can be found again once another app covers it or it's minimised.
        NSApp.setActivationPolicy(.regular)
        window.collectionBehavior.insert(.moveToActiveSpace)
        if window.isMiniaturized { window.deminiaturize(nil) }
        // Cooperative `NSApp.activate()` can be ignored for an `.accessory` app when another app is
        // active and hasn't yielded, leaving the window behind it.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    /// Centres a window on the screen the pointer is on. `NSWindow.center()` sets windows well
    /// above the middle, which looks off for small windows like the tour.
    private func centreExactly(_ window: NSWindow) {
        // A SwiftUI window isn't sized until its first layout. Size it now, or it's centred as a
        // tiny window and then grows up and to the right from there.
        if let view = window.contentViewController?.view, window.frame.width < 100 || window.frame.height < 100 {
            view.layoutSubtreeIfNeeded()
            let fitting = view.fittingSize
            if fitting.width > 0, fitting.height > 0 { window.setContentSize(fitting) }
        }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return window.center() }
        let size = window.frame.size
        window.setFrameOrigin(
            CGPoint(x: (visible.midX - size.width / 2).rounded(), y: (visible.midY - size.height / 2).rounded()))
    }

    /// Back to a menu bar–only app once none of Salad's windows is open.
    private func hideFromDockIfNoWindows(closing: NSWindow) {
        let windows = [settingsWindow, inspectorWindow, tourWindow, onboardingWindow].compactMap { $0 }
        let open = windows.contains { $0 !== closing && ($0.isVisible || $0.isMiniaturized) }
        if !open { NSApp.setActivationPolicy(.accessory) }
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        // After the other handlers: closing the tour may open the Accessibility window.
        defer { hideFromDockIfNoWindows(closing: window) }
        if window === onboardingWindow {
            // Stop polling once the user is done with onboarding; activation re-checks anyway.
            permission.stopMonitoring()
        }
        if window === tourWindow {
            // Closing the tour counts as seeing it; it can be reopened from Settings.
            UserDefaults.standard.set(true, forKey: Self.tourCompletedKey)
            modes?.allowsOwnWindows = false
            permission.stopMonitoring()
            if !permission.isGranted { showOnboarding() }
        }
        if window === settingsWindow {
            recorder.stop()
            settings?.saveNow()
        }
    }
}
