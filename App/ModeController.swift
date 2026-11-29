// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladAX
import SaladActions
import SaladHints
import SaladInput
import SaladKit
import SaladOverlay
import SaladSearch
import SaladSpaces
import SaladUI
import SaladVision

/// Runs label mode (PLAN.md F1) and search mode (F2), and performs the actions they pick (F3).
///
/// - **Label mode**: the hotkey labels every actionable element; typing a label acts on it.
///   `/` switches to search.
/// - **Search mode**: typing filters elements by their text; the best match is focused (green
///   ring), Tab/↓/⌃N and ⇧Tab/↑/⌃P move the focus, Shift+label jumps to a match, Return acts.
///
/// In both, modifiers on the confirming key pick the action (see `ClickAction.forConfirm`), and
/// pressing Return again right after a mouse click turns it into a double-click.
@MainActor
final class ModeController {
    enum Kind: String {
        case labels
        case search
        case scroll
    }

    private enum State {
        case idle
        /// Discovery is running. Keys typed meanwhile are buffered and replayed.
        case discovering(Kind, task: Task<Void, Never>, pending: [KeyInput])
        case labels(LabelSession)
        case search(SearchSession)
        case scroll(ScrollSession)
    }

    private struct ScrollSession {
        let pid: pid_t
        let areas: [ScrollArea]
        var active: Int
        /// When `g` was pressed, waiting for a second `g` (gg = top).
        var pendingG: ContinuousClock.Instant?
    }

    private struct LabelSession {
        let pid: pid_t
        let elements: [UIElementSnapshot]
        var matcher: LabelMatcher
    }

    private struct SearchSession {
        let pid: pid_t
        let elements: [UIElementSnapshot]
        let index: SearchIndex
        let windowFrame: CGRect?
        var query = ""
        /// Indices into `elements`, best match first.
        var results: [Int] = []
        /// Position in `results` of the focused match.
        var focus = 0
        /// Labels on the current results, for Shift+label jumps.
        var jump = LabelMatcher(labels: [])
        var inspecting = false

        var focused: UIElementSnapshot? {
            results.indices.contains(focus) ? elements[results[focus]] : nil
        }
    }

    /// Most search results that get a label at once.
    private static let maxResults = 300

    private let keyTap: KeyTap
    private let layout: KeyboardLayout
    private let discovery: ElementDiscovery
    private let overlay: OverlayController
    private let clicker: Clicker
    private let scrollFinder: ScrollAreaFinder
    private let profiles: AppProfiles
    private let enabler: AccessibilityEnabler
    /// The profile of the app the current mode works on.
    private var profile: AppProfile?
    /// Click with the mouse even where `AXPress` exists, for the current app.
    private var preferMouse = false
    private let scroller: Scroller
    private lazy var scrollHint = FloatingPanel(rootView: ScrollHintView())
    private var generator = LabelGenerator()
    private let canStart: () -> Bool
    private let feedback: Feedback
    private let stableLabels: StableLabelStore
    private let stats: StatsStore
    private let missionControl: MissionControlDiscovery
    private let vision: VisionEngine
    /// Kept up to date by the Mission Control watcher.
    private(set) var missionControlOpen = false
    private lazy var secureCapture = SecureInputCapture { [weak self] key in self?.handle(key) }
    /// While the welcome tour is open, Salad's own practice window may be labelled.
    var allowsOwnWindows = false
    /// Current settings, applied live by `apply(_:)`.
    private var settings = AppSettings()

    private let pillModel = SearchPillModel()
    private lazy var pill = FloatingPanel(rootView: SearchPillView(model: pillModel))
    private let inspectorModel = InspectorModel()
    private lazy var inspector = FloatingPanel(rootView: InspectorView(model: inspectorModel))

    private var state = State.idle
    private var activationObserver: NSObjectProtocol?
    /// After a mouse click, Return within the double-click interval sends the second click.
    private var pendingDouble: (target: UIElementSnapshot, pid: pid_t, deadline: ContinuousClock.Instant)?

    /// - Parameter canStart: Checks permissions; called on every activation.
    init(
        keyTap: KeyTap, layout: KeyboardLayout, discovery: ElementDiscovery, overlay: OverlayController,
        clicker: Clicker, scrollFinder: ScrollAreaFinder, scroller: Scroller, profiles: AppProfiles,
        enabler: AccessibilityEnabler, feedback: Feedback, stableLabels: StableLabelStore, stats: StatsStore,
        missionControl: MissionControlDiscovery, vision: VisionEngine,
        canStart: @escaping () -> Bool
    ) {
        self.keyTap = keyTap
        self.layout = layout
        self.discovery = discovery
        self.overlay = overlay
        self.clicker = clicker
        self.scrollFinder = scrollFinder
        self.profiles = profiles
        self.enabler = enabler
        self.scroller = scroller
        self.canStart = canStart
        self.feedback = feedback
        self.stableLabels = stableLabels
        self.stats = stats
        self.missionControl = missionControl
        self.vision = vision

        // Switching apps mid-mode makes the labels meaningless.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                // Salad itself becomes active while reading keys during Secure Input; that's no switch.
                guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
                self?.dismiss(reason: "app switched")
            }
        }
    }

    var isIdle: Bool {
        if case .idle = state { return true }
        return false
    }

    /// A mode's shortcut was pressed: starts that mode, ends it if it's running, or switches to
    /// it from another mode.
    func trigger(_ kind: Kind) {
        switch state {
        case .idle where kind == .labels && missionControlOpen:
            startMissionControl()
        case .idle:
            activate(kind)
        case .discovering(let running, _, _) where running == kind:
            dismiss(reason: "toggled off")
        case .labels where kind == .labels, .search where kind == .search, .scroll where kind == .scroll:
            dismiss(reason: "toggled off")
        default:
            let pid = currentPID
            dismiss(reason: "switching to \(kind.rawValue)")
            if let pid, let app = NSRunningApplication(processIdentifier: pid) {
                startDiscovery(kind, pid: pid, appName: app.localizedName ?? "app")
            } else {
                activate(kind)
            }
        }
    }

    /// The app the running mode works on.
    private var currentPID: pid_t? {
        switch state {
        case .idle, .discovering: NSWorkspace.shared.frontmostApplication?.processIdentifier
        case .labels(let session): session.pid
        case .search(let session): session.pid
        case .scroll(let session): session.pid
        }
    }

    /// Applies settings live (PLAN.md §4.14).
    func apply(_ settings: AppSettings) {
        self.settings = settings
        let alphabet = settings.labels.cleanedAlphabet
        generator = LabelGenerator(alphabet: alphabet.count >= 2 ? alphabet : LabelGenerator.defaultAlphabet)
        layout.matchPhysicalKeys = settings.labels.matchPhysicalKeys
        overlay.theme = LabelTheme(settings.appearance)
        overlay.labelPosition = settings.labels.position
        scroller.physics.speed = CGFloat(settings.scrolling.speed)
        scroller.physics.dashSpeed = CGFloat(settings.scrolling.dashSpeed)
        clicker.restoresCursor = settings.clicking.restoreCursor
        feedback.settings = settings.sounds
        stats.isEnabled = settings.stats.enabled
    }

    /// Whether Salad stays out of this app's way.
    func isIgnored(_ app: NSRunningApplication?) -> Bool {
        guard let bundleID = app?.bundleIdentifier else { return false }
        return settings.apps.ignored.contains(bundleID)
    }

    // MARK: Activation

    private func activate(_ kind: Kind) {
        guard canStart() else { return }
        guard let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier || allowsOwnWindows, !isIgnored(app)
        else { return }
        if SecureInput.isEnabled {
            // The tap can't see keys now; read them through Salad's own window instead.
            secureCapture.begin(returningTo: app)
        }
        startDiscovery(kind, pid: app.processIdentifier, appName: app.localizedName ?? app.bundleIdentifier ?? "app")
    }

    /// - Parameter chained: Started by the click chain, not by the user: an empty result just
    ///   ends quietly.
    private func startDiscovery(_ kind: Kind, pid: pid_t, appName: String, chained: Bool = false) {
        guard let visibleArea = Self.visibleArea() else { return }
        pendingDouble = nil
        keyTap.disarm()
        keyTap.isCapturing = true
        let started = ContinuousClock.now

        // Chromium and Electron apps build their tree only once asked. Normally that happened when
        // the app became active; if it's happening only now, give the tree a moment to fill in.
        let app = NSRunningApplication(processIdentifier: pid)
        let profile = app.map { profiles.profile(for: $0) }
        self.profile = profile
        let justEnabled = profile.map { enabler.prepare(pid: pid, profile: $0) } ?? false
        let warmUp: Duration = justEnabled ? .milliseconds(350) : .zero
        // Per-app setting, then the app's quirk, then the global setting.
        let override = profile?.bundleID.flatMap { settings.apps.overrides[$0] }
        let detection = override?.webDetection ?? profile?.quirk.detection ?? settings.clicking.webDetection
        preferMouse = override?.preferMouseClicks ?? profile?.prefersMouseClicks ?? false

        let task: Task<Void, Never>
        if kind == .scroll {
            let cursor = CGEvent(source: nil)?.location ?? .zero
            task = Task { [scrollFinder] in
                if warmUp > .zero { try? await Task.sleep(for: warmUp) }
                let result = await scrollFinder.find(pid: pid, visibleArea: visibleArea, cursor: cursor)
                self.presentScroll(result, appName: appName, started: started)
            }
        } else {
            task = Task { [discovery] in
                if warmUp > .zero { try? await Task.sleep(for: warmUp) }
                let result = await discovery.discover(
                    pid: pid, visibleArea: visibleArea, collectText: kind == .search, webDetection: detection)
                self.present(result, kind: kind, appName: appName, started: started, chained: chained)
            }
        }
        state = .discovering(kind, task: task, pending: [])
    }

    private func present(
        _ result: ElementDiscovery.Result, kind: Kind, appName: String, started: ContinuousClock.Instant,
        chained: Bool = false
    ) {
        guard case .discovering(kind, _, let pending) = state else { return }  // dismissed meanwhile

        let wantsVision = !chained && kind != .scroll && visionWanted(for: result)
        guard !result.elements.isEmpty || wantsVision else {
            Log.modes.notice(
                "Nothing to label in \(appName, privacy: .public) (\(result.scope.rawValue, privacy: .public))")
            if !chained { feedback.warning() }
            dismiss(reason: "nothing to label")
            return
        }

        switch kind {
        case .labels:
            let labels = assignLabels(to: result.elements, pid: result.pid)
            // With no accessible controls, the session starts empty and vision fills it in.
            overlay.show(zip(labels, result.elements).map { OverlayController.Item(label: $0, axFrame: $1.frame) })
            state = .labels(
                LabelSession(pid: result.pid, elements: result.elements, matcher: LabelMatcher(labels: labels)))
        case .search:
            var session = SearchSession(
                pid: result.pid, elements: result.elements, index: Self.searchIndex(for: result.elements),
                windowFrame: result.windowFrame)
            recompute(&session)
            showPill(for: session)
            state = .search(session)
        case .scroll:
            return
        }

        if !chained { stats.record(kind == .search ? .search : .labels) }
        let done = ContinuousClock.now
        Log.modes.info(
            "\(kind.rawValue, privacy: .public): \(result.elements.count, privacy: .public) elements in \(appName, privacy: .public) (\(result.scope.rawValue, privacy: .public), \(result.nodesVisited, privacy: .public) nodes). Discovery \(Self.ms(result.duration), privacy: .public) ms, total \(Self.ms(done - started), privacy: .public) ms"
        )
        for key in pending { handle(key) }
        if wantsVision, let windowID = result.windowID {
            startVision(windowID: windowID, pid: result.pid, axFrames: result.elements.map(\.frame))
        }
    }

    // MARK: Vision

    /// Whether vision should run for this result: on (globally or for this app), permitted, and
    /// a window to capture (not a menu).
    private func visionWanted(for result: ElementDiscovery.Result) -> Bool {
        guard result.scope == .focusedWindow, result.windowID != nil, WindowCapture.hasPermission else { return false }
        let bundleID = NSRunningApplication(processIdentifier: result.pid)?.bundleIdentifier
        let override = bundleID.flatMap { settings.apps.overrides[$0]?.vision }
        return override ?? settings.vision.enabled
    }

    /// Runs vision and adds what it finds to the running session (PLAN.md §4.11: accessibility
    /// labels show first, vision labels stream in when ready).
    private func startVision(windowID: CGWindowID, pid: pid_t, axFrames: [CGRect]) {
        Task { [vision] in
            let outcome: Swift.Result<VisionEngine.Result, Error>
            do {
                outcome = .success(try await vision.run(windowID: windowID, axFrames: axFrames))
            } catch {
                outcome = .failure(error)
            }
            self.addVision(outcome, pid: pid)
        }
    }

    private func addVision(_ outcome: Swift.Result<VisionEngine.Result, Error>, pid: pid_t) {
        guard case .success(let found) = outcome else {
            if case .failure(let error) = outcome {
                Log.modes.error("Vision failed: \(String(describing: error), privacy: .public)")
            }
            if case .labels(let session) = state, session.elements.isEmpty { dismissEmpty() }
            return
        }
        Log.modes.info(
            "Vision: \(found.detections.count, privacy: .public) new elements in \(Self.ms(found.duration), privacy: .public) ms\(found.usedDetector ? "" : " (text only)", privacy: .public)"
        )
        let added = found.detections.map { detection in
            UIElementSnapshot(
                element: AXElement.application(pid: pid), role: "SaladVision",
                subrole: detection.kind == .text ? "text" : "control", text: ElementText(content: detection.text),
                frame: detection.frame, canPress: false, depth: 0)
        }

        switch state {
        case .labels(var session) where session.pid == pid:
            guard !added.isEmpty else {
                if session.elements.isEmpty { dismissEmpty() }
                return
            }
            let typed = session.matcher.typed
            let newLabels = generator.labels(count: added.count, avoiding: Set(session.matcher.labels))
            let labels = session.matcher.labels + newLabels
            session = LabelSession(pid: pid, elements: session.elements + added, matcher: LabelMatcher(labels: labels))
            for character in typed { _ = session.matcher.type(character) }
            overlay.show(zip(labels, session.elements).map { OverlayController.Item(label: $0, axFrame: $1.frame) })
            overlay.update(typed: session.matcher.typed)
            state = .labels(session)
        case .search(var session) where session.pid == pid:
            guard !added.isEmpty else { return }
            let elements = session.elements + added
            var updated = SearchSession(
                pid: pid, elements: elements, index: Self.searchIndex(for: elements), windowFrame: session.windowFrame)
            updated.query = session.query
            updated.inspecting = session.inspecting
            session = updated
            recompute(&session)
            state = .search(session)
        default:
            return  // the mode ended or moved on meanwhile
        }
    }

    private func dismissEmpty() {
        feedback.warning()
        dismiss(reason: "nothing to label")
    }

    private func presentScroll(_ result: ScrollAreaFinder.Result, appName: String, started: ContinuousClock.Instant) {
        guard case .discovering(.scroll, _, let pending) = state else { return }
        guard !result.areas.isEmpty else {
            Log.modes.notice("Nothing to scroll in \(appName, privacy: .public)")
            feedback.warning()
            dismiss(reason: "nothing to scroll")
            return
        }
        stats.record(.scroll)
        let session = ScrollSession(pid: result.pid, areas: result.areas, active: result.initial)
        state = .scroll(session)
        activateArea(session)
        if let space = CoordinateSpace.current() {
            let frame = space.cocoaRect(fromAX: result.windowFrame ?? result.areas[result.initial].frame)
            scrollHint.show(topCenter: CGPoint(x: frame.midX, y: frame.minY + 56))
        }
        Log.modes.info(
            "scroll: \(result.areas.count, privacy: .public) areas in \(appName, privacy: .public). Found in \(Self.ms(result.duration), privacy: .public) ms, total \(Self.ms(ContinuousClock.now - started), privacy: .public) ms"
        )
        for key in pending { handle(key) }
    }

    // MARK: Keys

    /// Every key pressed while capturing (or an armed key) ends up here, on the main actor.
    func handle(_ key: KeyInput) {
        switch state {
        case .idle:
            handleArmed(key)
        case .discovering(let kind, let task, var pending):
            if key.keyCode == KeyCode.escape { return dismiss(reason: "escape") }
            pending.append(key)
            state = .discovering(kind, task: task, pending: pending)
        case .labels(var session):
            if key.isDown { processLabels(key, in: &session) }
        case .search(var session):
            if key.isDown { processSearch(key, in: &session) }
        case .scroll(var session):
            processScroll(key, in: &session)
        }
    }

    private func processScroll(_ key: KeyInput, in session: inout ScrollSession) {
        let character = layout.character(for: key.keyCode)
        let direction: ScrollDirection? =
            switch character {
            case "h": .left
            case "j": .down
            case "k": .up
            case "l": .right
            default: nil
            }

        // Held keys scroll until released; auto-repeat is ignored (the loop handles holding).
        if let direction {
            if key.isDown { scroller.press(direction) } else { scroller.release(direction) }
            return
        }
        guard key.isDown else { return }
        if key.keyCode == KeyCode.escape { return dismiss(reason: "escape") }
        guard !key.isRepeat else { return }

        let modifiers = key.modifiers
        switch key.keyCode {
        case KeyCode.tab:
            return switchArea(by: modifiers.contains(.maskShift) ? -1 : 1, in: &session)
        case KeyCode.downArrow:
            return switchArea(by: 1, in: &session)
        case KeyCode.upArrow:
            return switchArea(by: -1, in: &session)
        default:
            break
        }
        guard let character else { return }

        if modifiers == [.maskControl], character == "n" || character == "p" {
            return switchArea(by: character == "n" ? 1 : -1, in: &session)
        }
        if let digit = character.wholeNumberValue, modifiers.isEmpty {
            guard digit < session.areas.count else { return feedback.warning() }
            session.active = digit
            state = .scroll(session)
            return activateArea(session)
        }

        let area = session.areas[session.active]
        switch (character, modifiers) {
        case ("d", []):
            scroller.halfPage(down: true)
        case ("u", []):
            scroller.halfPage(down: false)
        case ("g", [.maskShift]):
            session.pendingG = nil
            scroller.toEdge(top: false, verticalBar: area.verticalBar, pid: session.pid)
        case ("g", []):
            if let pending = session.pendingG, ContinuousClock.now - pending < .milliseconds(500) {
                session.pendingG = nil
                scroller.toEdge(top: true, verticalBar: area.verticalBar, pid: session.pid)
            } else {
                session.pendingG = ContinuousClock.now
            }
        default:
            return
        }
        state = .scroll(session)
    }

    private func switchArea(by step: Int, in session: inout ScrollSession) {
        guard session.areas.count > 1 else { return feedback.warning() }
        let count = session.areas.count
        session.active = ((session.active + step) % count + count) % count
        state = .scroll(session)
        activateArea(session)
    }

    private func activateArea(_ session: ScrollSession) {
        scroller.begin(in: session.areas[session.active].frame)
        overlay.showScrollAreas(session.areas.map(\.frame), active: session.active)
    }

    private func processLabels(_ key: KeyInput, in session: inout LabelSession) {
        if key.keyCode == KeyCode.escape { return dismiss(reason: "escape") }

        switch key.keyCode {
        case KeyCode.delete:
            session.matcher.backspace()
            state = .labels(session)
            overlay.update(typed: session.matcher.typed)
            return
        case KeyCode.space where session.matcher.typed.isEmpty && key.modifiers.isEmpty && !key.isRepeat:
            // Space with nothing typed switches to scroll mode.
            overlay.hide()
            let app = NSRunningApplication(processIdentifier: session.pid)
            return startDiscovery(.scroll, pid: session.pid, appName: app?.localizedName ?? "app")
        case KeyCode.space, KeyCode.returnKey, KeyCode.keypadEnter:
            if !session.matcher.typed.isEmpty, let only = session.matcher.onlyCandidate {
                remember(only, in: session)
                act(ClickAction.forConfirm(modifiers: key.modifiers), on: session.elements[only], pid: session.pid)
            }
            return
        default:
            break
        }

        guard !key.isRepeat, let character = layout.character(for: key.keyCode) else { return }

        // `/` switches to search, with text collected for this app.
        if character == "/", key.modifiers.isEmpty {
            overlay.hide()
            let app = NSRunningApplication(processIdentifier: session.pid)
            return startDiscovery(.search, pid: session.pid, appName: app?.localizedName ?? "app")
        }

        guard generator.alphabet.contains(character) else { return }
        switch session.matcher.type(character) {
        case .matched(let index):
            // Modifiers held on the last letter pick the action, e.g. ⇧ for right-click.
            remember(index, in: session)
            act(ClickAction.forConfirm(modifiers: key.modifiers), on: session.elements[index], pid: session.pid)
        case .narrowed:
            state = .labels(session)
            overlay.update(typed: session.matcher.typed)
        case .rejected:
            feedback.warning()
        }
    }

    private func processSearch(_ key: KeyInput, in session: inout SearchSession) {
        if key.keyCode == KeyCode.escape { return dismiss(reason: "escape") }
        let modifiers = key.modifiers

        switch key.keyCode {
        case KeyCode.returnKey, KeyCode.keypadEnter:
            guard let target = session.focused else { return feedback.warning() }
            return act(ClickAction.forConfirm(modifiers: modifiers), on: target, pid: session.pid)
        case KeyCode.tab:
            return moveFocus(modifiers.contains(.maskShift) ? -1 : 1, in: &session)
        case KeyCode.downArrow:
            return moveFocus(1, in: &session)
        case KeyCode.upArrow:
            return moveFocus(-1, in: &session)
        case KeyCode.delete:
            if modifiers.contains(.maskCommand) || modifiers.contains(.maskAlternate) {
                session.query = ""
            } else if !session.query.isEmpty {
                session.query.removeLast()
            }
            return queryChanged(&session)
        case KeyCode.space where modifiers.isEmpty:
            session.query.append(" ")
            return queryChanged(&session)
        default:
            break
        }

        guard let character = layout.character(for: key.keyCode) else { return }

        if modifiers == [.maskControl] {
            if character == "n" { moveFocus(1, in: &session) }
            if character == "p" { moveFocus(-1, in: &session) }
            return
        }

        if modifiers == [.maskShift] {
            // Shift+letters type a label to jump focus to that match.
            if generator.alphabet.contains(character) {
                return jump(character, in: &session)
            }
            // Other shifted keys type their shifted character; `?` toggles the inspector.
            guard let shifted = layout.shiftedCharacter(for: key.keyCode) else { return }
            if shifted == "?" {
                session.inspecting.toggle()
                state = .search(session)
                return updateInspector(session)
            }
            session.query.append(shifted)
            return queryChanged(&session)
        }

        guard modifiers.isEmpty, !key.isRepeat || session.query.count > 0 else { return }
        session.query.append(character)
        queryChanged(&session)
    }

    private func queryChanged(_ session: inout SearchSession) {
        recompute(&session)
        state = .search(session)
    }

    private func moveFocus(_ step: Int, in session: inout SearchSession) {
        guard !session.results.isEmpty else { return feedback.warning() }
        let count = session.results.count
        session.focus = ((session.focus + step) % count + count) % count
        session.jump = LabelMatcher(labels: session.jump.labels)
        state = .search(session)
        renderFocus(session)
    }

    private func jump(_ character: Character, in session: inout SearchSession) {
        switch session.jump.type(character) {
        case .matched(let position):
            session.focus = position
            session.jump = LabelMatcher(labels: session.jump.labels)
            overlay.update(typed: "")
            state = .search(session)
            renderFocus(session)
        case .narrowed:
            state = .search(session)
            overlay.update(typed: session.jump.typed)
        case .rejected:
            feedback.warning()
        }
    }

    // MARK: Search rendering

    private func recompute(_ session: inout SearchSession) {
        let trimmed = session.query.trimmingCharacters(in: .whitespaces)
        let all = trimmed == "*" || trimmed == ";"
        let matches = all ? Array(session.elements.indices) : session.index.search(session.query)
        session.results = Array(matches.prefix(Self.maxResults))
        session.focus = 0
        let labels = generator.labels(count: session.results.count)
        session.jump = LabelMatcher(labels: labels)

        overlay.show(
            zip(labels, session.results).map { OverlayController.Item(label: $0, axFrame: session.elements[$1].frame) })
        renderFocus(session)
    }

    private func renderFocus(_ session: SearchSession) {
        overlay.setFocus(session.focused?.frame)
        pillModel.query = session.query
        pillModel.matchCount = session.results.count
        pillModel.focusedName = session.focused.map(Self.describe)
        pill.refit()
        updateInspector(session)
    }

    private func showPill(for session: SearchSession) {
        guard let space = CoordinateSpace.current() else { return }
        let top: CGPoint
        if let window = session.windowFrame {
            let cocoa = space.cocoaRect(fromAX: window)
            top = CGPoint(x: cocoa.midX, y: cocoa.maxY - 44)
        } else if let screen = NSScreen.main {
            top = CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.maxY - 80)
        } else {
            return
        }
        pill.show(topCenter: top)
    }

    private func updateInspector(_ session: SearchSession) {
        guard session.inspecting, let target = session.focused, let space = CoordinateSpace.current() else {
            inspector.hide()
            return
        }
        inspectorModel.rows = Self.inspectorRows(for: target)
        let cocoa = space.cocoaRect(fromAX: target.frame)
        inspector.show(topCenter: CGPoint(x: cocoa.midX, y: cocoa.minY - 10))
    }

    // MARK: Mission Control

    /// Mission Control opened: label its thumbnails right away, if the user wants that.
    func missionControlDidOpen(autoActivate: Bool) {
        missionControlOpen = true
        if autoActivate, isIdle { startMissionControl() }
    }

    func missionControlDidClose() {
        missionControlOpen = false
        if currentPID == MissionControl.dockPID, !isIdle { dismiss(reason: "Mission Control closed") }
    }

    /// Labels Mission Control's window thumbnails and desktops (PLAN.md F11).
    private func startMissionControl() {
        guard canStart() else { return }
        pendingDouble = nil
        keyTap.disarm()
        keyTap.isCapturing = true
        let started = ContinuousClock.now
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .map(\.processIdentifier)

        let task = Task { [missionControl] in
            let result = await missionControl.discover(appPIDs: apps)
            self.presentMissionControl(result, started: started)
        }
        state = .discovering(.labels, task: task, pending: [])
    }

    private func presentMissionControl(_ result: MissionControlDiscovery.Result?, started: ContinuousClock.Instant) {
        guard case .discovering(.labels, _, let pending) = state else { return }
        guard let result, !result.elements.isEmpty else {
            // The watcher was wrong, or Mission Control closed meanwhile: label the app instead.
            dismiss(reason: "Mission Control not open")
            missionControlOpen = false
            return activate(.labels)
        }
        profile = nil
        preferMouse = false
        let labels = generator.labels(count: result.elements.count)
        let items = zip(labels, zip(result.elements, result.owners)).map { label, entry in
            OverlayController.Item(
                label: label, axFrame: entry.0.frame, position: .center,
                icon: entry.1.flatMap { NSRunningApplication(processIdentifier: $0)?.icon })
        }
        overlay.show(items)
        state = .labels(
            LabelSession(pid: result.dockPID, elements: result.elements, matcher: LabelMatcher(labels: labels)))
        stats.record(.labels)
        Log.modes.info(
            "Mission Control: \(result.elements.count, privacy: .public) thumbnails in \(Self.ms(result.duration), privacy: .public) ms, total \(Self.ms(ContinuousClock.now - started), privacy: .public) ms"
        )
        for key in pending { handle(key) }
    }

    // MARK: Stable labels

    /// Labels for `elements`: remembered ones where possible (PLAN.md §4.4), fresh ones around them.
    ///
    /// A remembered label is used only when its element's signature appears once on screen
    /// (two identical "Delete" buttons can't share one label), when it can be typed with the
    /// current letters, and when it doesn't clash with another remembered label shown.
    private func assignLabels(to elements: [UIElementSnapshot], pid: pid_t) -> [String] {
        guard settings.labels.stableLabels,
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        else { return generator.labels(count: elements.count) }

        let remembered = stableLabels.labels(for: bundleID)
        guard !remembered.isEmpty else { return generator.labels(count: elements.count) }
        let alphabet = Set(generator.alphabet)
        var counts: [String: Int] = [:]
        for element in elements { counts[element.signature, default: 0] += 1 }

        var fixed: [Int: String] = [:]
        var used = Set<String>()
        for (index, element) in elements.enumerated() where counts[element.signature] == 1 {
            guard let label = remembered[element.signature]?.label, label.allSatisfy(alphabet.contains),
                !used.contains(where: { LabelGenerator.conflict($0, label) })
            else { continue }
            fixed[index] = label
            used.insert(label)
        }

        var fresh = generator.labels(count: elements.count - fixed.count, avoiding: used).makeIterator()
        return elements.indices.map { fixed[$0] ?? fresh.next() ?? "" }
    }

    /// Remembers the label an element was clicked with.
    private func remember(_ index: Int, in session: LabelSession) {
        guard settings.labels.stableLabels,
            let bundleID = NSRunningApplication(processIdentifier: session.pid)?.bundleIdentifier
        else { return }
        let element = session.elements[index]
        // Only an element that's unique on screen can be told apart next time.
        guard session.elements.filter({ $0.signature == element.signature }).count == 1 else { return }
        stableLabels.record(
            session.matcher.labels[index], signature: element.signature, bundleID: bundleID, name: element.title,
            role: element.role)
    }

    // MARK: Acting

    private func act(_ action: ClickAction, on target: UIElementSnapshot, pid: pid_t) {
        dismiss(reason: action.rawValue)
        Log.modes.info("\(action.rawValue, privacy: .public): \(target.role, privacy: .public)")
        let method = clicker.perform(action, on: target, pid: pid, preferMouse: preferMouse)
        feedback.click()
        stats.recordClick(bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)

        // Return again soon after a mouse click makes it a double-click.
        if action == .click, method == .mouse {
            let interval = Duration.milliseconds(Int(min(NSEvent.doubleClickInterval, 0.5) * 1000))
            pendingDouble = (target, pid, ContinuousClock.now + interval)
            keyTap.arm(keyCode: KeyCode.returnKey, for: interval)
        }
        chain(after: action, on: target, pid: pid)
    }

    /// Roles where the click chain stops: the user wants to type now.
    static let textInputRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]

    /// The click chain (PLAN.md F6): once the app has reacted to the click, labels come back,
    /// so menus, submenus and multi-step dialogs can be clicked through without the shortcut.
    private func chain(after action: ClickAction, on target: UIElementSnapshot, pid: pid_t) {
        let mode = settings.clicking.clickChain
        guard mode != .off, action != .hover, action != .focus,
            !Self.textInputRoles.contains(target.role), target.subrole != "AXSearchField"
        else { return }

        Task { @MainActor [weak self] in
            let outcome = await UISettleWaiter.wait(pid: pid)
            guard let self else { return }
            // A pending double-click owns Return for a moment; let it play out first.
            if let pending = self.pendingDouble {
                let remaining = pending.deadline - ContinuousClock.now
                if remaining > .zero { try? await Task.sleep(for: remaining) }
            }
            guard self.isIdle, mode == .always || outcome.menuOpened else { return }
            // The click may have switched apps (opened a link elsewhere): chain only in the same app.
            guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
                NSWorkspace.shared.frontmostApplication?.processIdentifier == pid || outcome.menuOpened
            else { return }
            Log.modes.info(
                "Click chain: labels again (\(outcome.menuOpened ? "menu opened" : "after click", privacy: .public))")
            self.startDiscovery(.labels, pid: pid, appName: app.localizedName ?? "app", chained: true)
        }
    }

    private func handleArmed(_ key: KeyInput) {
        guard let pending = pendingDouble else { return }
        pendingDouble = nil
        guard key.keyCode == KeyCode.returnKey, ContinuousClock.now < pending.deadline else { return }
        Log.modes.info("doubleClick: \(pending.target.role, privacy: .public)")
        clicker.perform(.doubleClick, on: pending.target, pid: pending.pid)
        feedback.click()
    }

    func dismiss(reason: String) {
        if case .discovering(_, let task, _) = state { task.cancel() }
        guard !isIdle else { return }
        overlay.hide()
        pill.hide()
        inspector.hide()
        scrollHint.hide()
        scroller.end()
        keyTap.isCapturing = false
        secureCapture.end()
        state = .idle
        Log.modes.debug("Mode ended: \(reason, privacy: .public)")
    }

    // MARK: Helpers

    static func searchIndex(for elements: [UIElementSnapshot]) -> SearchIndex {
        let cursor = CGEvent(source: nil)?.location ?? .zero
        let fields = elements.map { element -> [SearchIndex.Field] in
            let text = element.text
            let weighted: [(String?, Double)] = [
                (text.title, 1.0), (text.description, 0.9), (text.content, 0.85), (text.placeholder, 0.8),
                (text.help, 0.6), (text.roleDescription, 0.5), (text.identifier, 0.4),
            ]
            return weighted.compactMap { value, weight in value.map { SearchIndex.Field($0, weight: weight) } }
        }
        // Ties go to elements nearer the pointer.
        let distances = elements.map { element -> Double in
            let center = element.frame.center
            return Double(hypot(center.x - cursor.x, center.y - cursor.y))
        }
        return SearchIndex(fields: fields, tieBreakers: distances)
    }

    static func describe(_ element: UIElementSnapshot) -> String {
        let kind = element.text.roleDescription ?? element.role.replacingOccurrences(of: "AX", with: "")
        guard let name = element.text.displayName else { return kind }
        return "\(name) · \(kind)"
    }

    static func inspectorRows(for element: UIElementSnapshot) -> [InspectorModel.Row] {
        let text = element.text
        let frame = element.frame
        var rows: [InspectorModel.Row] = [
            .init("Role", [element.role, element.subrole].compactMap { $0 }.joined(separator: " · "))
        ]
        let optional: [(String, String?)] = [
            ("Title", text.title), ("Description", text.description), ("Text", text.content),
            ("Placeholder", text.placeholder), ("Help", text.help), ("Kind", text.roleDescription),
            ("Identifier", text.identifier),
        ]
        rows += optional.compactMap { name, value in value.map { .init(name, $0) } }
        rows.append(.init("Frame", "\(Int(frame.minX)), \(Int(frame.minY))  \(Int(frame.width))×\(Int(frame.height))"))
        rows.append(.init("Click", element.canPress ? "accessibility press" : "mouse click"))
        return rows
    }

    /// The union of all screens in AX coordinates.
    static func visibleArea() -> CGRect? {
        guard let space = CoordinateSpace.current() else { return nil }
        return NSScreen.screens.map { space.axRect(fromCocoa: $0.frame) }.reduce(CGRect.null) { $0.union($1) }
    }

    static func ms(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        let total = Double(seconds) * 1000 + Double(attoseconds) / 1e15
        return String(format: "%.1f", total)
    }
}
