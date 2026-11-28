// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladAX
import SaladActions
import SaladHints
import SaladInput
import SaladKit
import SaladOverlay
import SaladSearch
import SaladUI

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
    private lazy var secureCapture = SecureInputCapture { [weak self] key in self?.handle(key) }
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
        enabler: AccessibilityEnabler, feedback: Feedback, canStart: @escaping () -> Bool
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
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier, !isIgnored(app)
        else { return }
        if SecureInput.isEnabled {
            // The tap can't see keys now; read them through Salad's own window instead.
            secureCapture.begin(returningTo: app)
        }
        startDiscovery(kind, pid: app.processIdentifier, appName: app.localizedName ?? app.bundleIdentifier ?? "app")
    }

    private func startDiscovery(_ kind: Kind, pid: pid_t, appName: String) {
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
                self.present(result, kind: kind, appName: appName, started: started)
            }
        }
        state = .discovering(kind, task: task, pending: [])
    }

    private func present(
        _ result: ElementDiscovery.Result, kind: Kind, appName: String, started: ContinuousClock.Instant
    ) {
        guard case .discovering(kind, _, let pending) = state else { return }  // dismissed meanwhile

        guard !result.elements.isEmpty else {
            Log.modes.notice(
                "Nothing to label in \(appName, privacy: .public) (\(result.scope.rawValue, privacy: .public))")
            feedback.warning()
            dismiss(reason: "nothing to label")
            return
        }

        switch kind {
        case .labels:
            let labels = generator.labels(count: result.elements.count)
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

        let done = ContinuousClock.now
        Log.modes.info(
            "\(kind.rawValue, privacy: .public): \(result.elements.count, privacy: .public) elements in \(appName, privacy: .public) (\(result.scope.rawValue, privacy: .public), \(result.nodesVisited, privacy: .public) nodes). Discovery \(Self.ms(result.duration), privacy: .public) ms, total \(Self.ms(done - started), privacy: .public) ms"
        )
        for key in pending { handle(key) }
    }

    private func presentScroll(_ result: ScrollAreaFinder.Result, appName: String, started: ContinuousClock.Instant) {
        guard case .discovering(.scroll, _, let pending) = state else { return }
        guard !result.areas.isEmpty else {
            Log.modes.notice("Nothing to scroll in \(appName, privacy: .public)")
            feedback.warning()
            dismiss(reason: "nothing to scroll")
            return
        }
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

    // MARK: Acting

    private func act(_ action: ClickAction, on target: UIElementSnapshot, pid: pid_t) {
        dismiss(reason: action.rawValue)
        Log.modes.info("\(action.rawValue, privacy: .public): \(target.role, privacy: .public)")
        let method = clicker.perform(action, on: target, pid: pid, preferMouse: preferMouse)
        feedback.click()

        // Return again soon after a mouse click makes it a double-click.
        if action == .click, method == .mouse {
            let interval = Duration.milliseconds(Int(min(NSEvent.doubleClickInterval, 0.5) * 1000))
            pendingDouble = (target, pid, ContinuousClock.now + interval)
            keyTap.arm(keyCode: KeyCode.returnKey, for: interval)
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
