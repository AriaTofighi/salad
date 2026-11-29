// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladInput
import SaladKit

/// Turns the user's shortcut settings into listeners, and their presses into actions
/// (PLAN.md §4.2).
///
/// Every shortcut is matched in the key tap, which swallows it so the app never sees it.
/// Chords are also registered with Carbon (`RegisterEventHotKey`) as a fallback that still
/// works while Secure Input hides keys from the tap. When both see a press, it counts once.
@MainActor
final class ShortcutRouter {
    enum Action: Int, CaseIterable {
        case labels = 1
        case search = 2
        case scroll = 3
        case palette = 4
        case grid = 5
    }

    private let keyTap: KeyTap
    private let onAction: (Action) -> Void
    private var carbonIDs: [UInt32] = []
    private var shortcuts = AppSettings.Shortcuts()
    private var lastFired: [Action: ContinuousClock.Instant] = [:]
    private var frontmostIgnored = false
    /// While a new shortcut is being recorded in Settings, none of them fire.
    var isSuspended = false {
        didSet { refreshListening() }
    }

    init(keyTap: KeyTap, onAction: @escaping (Action) -> Void) {
        self.keyTap = keyTap
        self.onAction = onAction
    }

    func apply(_ shortcuts: AppSettings.Shortcuts) {
        self.shortcuts = shortcuts
        var chords: [KeyTap.Chord: Int] = [:]
        var taps: [ModifierTapDetector.Target] = []
        for action in Action.allCases {
            switch shortcut(for: action) {
            case .chord(let keyCode, let modifiers):
                chords[KeyTap.Chord(keyCode: CGKeyCode(keyCode), modifiers: modifiers)] = action.rawValue
            case .modifierTap(let key, let double):
                taps.append(.init(id: action.rawValue, key: key, double: double))
            case nil:
                break
            }
        }
        keyTap.setShortcuts(chords: chords, modifierTaps: taps)
        refreshListening()
    }

    /// The frontmost app is on the ignored list: let its shortcuts through.
    func setFrontmostIgnored(_ ignored: Bool) {
        guard ignored != frontmostIgnored else { return }
        frontmostIgnored = ignored
        refreshListening()
    }

    /// Called from the key tap and from Carbon.
    func fire(_ id: Int) {
        guard !isSuspended, let action = Action(rawValue: id) else { return }
        let now = ContinuousClock.now
        if let last = lastFired[action], now - last < .milliseconds(250) { return }
        lastFired[action] = now
        onAction(action)
    }

    private func shortcut(for action: Action) -> Shortcut? {
        switch action {
        case .labels: shortcuts.labels
        case .search: shortcuts.search
        case .scroll: shortcuts.scroll
        case .palette: shortcuts.palette
        case .grid: shortcuts.grid
        }
    }

    private func refreshListening() {
        let quiet = isSuspended || frontmostIgnored
        keyTap.setPassThrough(quiet)

        // A Carbon hotkey swallows its key in every app, so it's only registered while Salad is
        // actually listening. Hyper chords are left out: the Hyper key works through the tap,
        // which Secure Input blocks anyway.
        for id in carbonIDs { HotKeyCenter.shared.unregister(id) }
        carbonIDs.removeAll()
        guard !quiet else { return }
        for action in Action.allCases {
            guard case .chord(let keyCode, let modifiers) = shortcut(for: action), modifiers != .hyper else { continue }
            let shortcut = HotKeyCenter.Shortcut(keyCode: UInt32(keyCode), carbonModifiers: modifiers.carbon)
            if let id = HotKeyCenter.shared.register(shortcut, handler: { [weak self] in self?.fire(action.rawValue) })
            {
                carbonIDs.append(id)
            } else {
                Log.app.error("Another app already uses the \(String(describing: action), privacy: .public) shortcut")
            }
        }
    }
}
