// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladAX
import SaladActions
import SaladHints
import SaladInput
import SaladKit
import SaladOverlay

/// Label mode (PLAN.md F1): hotkey → labels on every actionable element of the frontmost
/// app → type a label → it's clicked.
@MainActor
final class LabelModeController {
    private enum State {
        case idle
        /// Discovery is running. Keys typed meanwhile are buffered and replayed.
        case discovering(task: Task<Void, Never>, pending: [KeyInput])
        case active(Session)
    }

    private struct Session {
        let pid: pid_t
        let elements: [UIElementSnapshot]
        var matcher: LabelMatcher
    }

    private let keyTap: KeyTap
    private let layout: KeyboardLayout
    private let discovery: ElementDiscovery
    private let overlay: OverlayController
    private let clicker: Clicker
    private let generator = LabelGenerator()
    private let canStart: () -> Bool

    private var state = State.idle
    private var lastToggle = ContinuousClock.now - .seconds(1)
    private var activationObserver: NSObjectProtocol?

    /// - Parameter canStart: Checks permissions; called on every activation.
    init(
        keyTap: KeyTap, layout: KeyboardLayout, discovery: ElementDiscovery, overlay: OverlayController,
        clicker: Clicker, canStart: @escaping () -> Bool
    ) {
        self.keyTap = keyTap
        self.layout = layout
        self.discovery = discovery
        self.overlay = overlay
        self.clicker = clicker
        self.canStart = canStart

        // Switching apps mid-mode makes the labels meaningless.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss(reason: "app switched") }
        }
    }

    var isIdle: Bool {
        if case .idle = state { return true }
        return false
    }

    /// The hotkey: starts label mode, or ends it if it's running.
    func toggle() {
        // The same press can arrive through both the hotkey and the key tap; count it once.
        let now = ContinuousClock.now
        guard now - lastToggle > .milliseconds(200) else { return }
        lastToggle = now

        if isIdle { activate() } else { dismiss(reason: "toggled off") }
    }

    // MARK: Activation

    private func activate() {
        guard canStart() else { return }
        guard !SecureInput.isEnabled else {
            Log.modes.notice("Not starting: Secure Input is on, so typed labels can't be read")
            NSSound.beep()
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return }
        guard let visibleArea = Self.visibleArea() else { return }

        let pid = app.processIdentifier
        let appName = app.localizedName ?? app.bundleIdentifier ?? "pid \(pid)"
        let started = ContinuousClock.now
        keyTap.isCapturing = true

        let task = Task { [discovery] in
            let result = await discovery.discover(pid: pid, visibleArea: visibleArea)
            self.present(result, appName: appName, started: started)
        }
        state = .discovering(task: task, pending: [])
    }

    private func present(_ result: ElementDiscovery.Result, appName: String, started: ContinuousClock.Instant) {
        guard case .discovering(_, let pending) = state else { return }  // dismissed meanwhile

        guard !result.elements.isEmpty else {
            Log.modes.notice(
                "Nothing to label in \(appName, privacy: .public) (\(result.scope.rawValue, privacy: .public))")
            NSSound.beep()
            dismiss(reason: "nothing to label")
            return
        }

        let labels = generator.labels(count: result.elements.count)
        let items = zip(labels, result.elements).map { OverlayController.Item(label: $0, axFrame: $1.frame) }
        let renderStart = ContinuousClock.now
        overlay.show(items)
        let done = ContinuousClock.now

        Log.modes.info(
            "Labels: \(result.elements.count, privacy: .public) in \(appName, privacy: .public) (\(result.scope.rawValue, privacy: .public), \(result.nodesVisited, privacy: .public) nodes\(result.hitNodeLimit ? ", node limit hit" : "", privacy: .public)). Discovery \(Self.ms(result.duration), privacy: .public) ms, render \(Self.ms(done - renderStart), privacy: .public) ms, total \(Self.ms(done - started), privacy: .public) ms"
        )

        state = .active(Session(pid: result.pid, elements: result.elements, matcher: LabelMatcher(labels: labels)))
        for key in pending { handle(key) }
    }

    // MARK: Keys

    /// Every key pressed while capturing ends up here, on the main actor.
    func handle(_ key: KeyInput) {
        switch state {
        case .idle:
            return
        case .discovering(let task, var pending):
            if key.keyCode == KeyCode.escape { return dismiss(reason: "escape") }
            pending.append(key)
            state = .discovering(task: task, pending: pending)
        case .active(var session):
            process(key, in: &session)
        }
    }

    private func process(_ key: KeyInput, in session: inout Session) {
        if key.keyCode == KeyCode.escape { return dismiss(reason: "escape") }
        if key.keyCode == KeyCode.space, key.modifiers == [.maskCommand, .maskShift] { return toggle() }

        switch key.keyCode {
        case KeyCode.delete:
            session.matcher.backspace()
            state = .active(session)
            overlay.update(typed: session.matcher.typed)
            return
        case KeyCode.space, KeyCode.returnKey, KeyCode.keypadEnter:
            if !session.matcher.typed.isEmpty, let only = session.matcher.onlyCandidate {
                return act(on: only, in: session)
            }
            return
        default:
            break
        }

        guard !key.isRepeat, let character = layout.character(for: key.keyCode),
            generator.alphabet.contains(character)
        else { return }

        switch session.matcher.type(character) {
        case .matched(let index):
            act(on: index, in: session)
        case .narrowed:
            state = .active(session)
            overlay.update(typed: session.matcher.typed)
        case .rejected:
            NSSound.beep()
        }
    }

    private func act(on index: Int, in session: Session) {
        let target = session.elements[index]
        dismiss(reason: "clicked")
        Log.modes.info("Clicking \(target.role, privacy: .public) \(target.title ?? "", privacy: .private)")
        clicker.click(target, pid: session.pid)
    }

    func dismiss(reason: String) {
        if case .discovering(let task, _) = state { task.cancel() }
        if isIdle { return }
        overlay.hide()
        keyTap.isCapturing = false
        state = .idle
        Log.modes.debug("Label mode ended: \(reason, privacy: .public)")
    }

    // MARK: Helpers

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
