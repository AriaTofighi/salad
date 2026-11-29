// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import SaladKit
import os

/// The active key tap (PLAN.md §4.2, input paths 2 and 3).
///
/// - Matches Salad's shortcuts: chords (swallowed, so the app never sees them) and modifier
///   taps (from `flagsChanged`).
/// - While a mode is capturing, swallows key presses and releases and hands them to `onKey`.
/// - Makes Caps Lock (remapped to F18 by `HyperKeyMapping`) act as ⌃⌥⇧⌘.
/// - A separate listen-only tap watches clicks and scrolls, only to cancel a pending modifier
///   tap: listen-only, so it can never delay or block a click.
///
/// Runs on its own thread with its own run loop. Callbacks only take a lock and enqueue;
/// nothing slow runs in them, so macOS never disables the tap for being slow. If it does
/// disable it anyway, it's re-enabled immediately.
public final class KeyTap: @unchecked Sendable {
    // @unchecked: mutable state is behind `state`'s lock, or written once in `start()` before the
    // tap thread runs.

    /// A chord as the tap matches it.
    public struct Chord: Hashable, Sendable {
        public let keyCode: CGKeyCode
        public let modifiers: ModifierSet

        public init(keyCode: CGKeyCode, modifiers: ModifierSet) {
            self.keyCode = keyCode
            self.modifiers = modifiers
        }
    }

    private struct State: Sendable {
        var swallow = SwallowState()
        var chords: [Chord: Int] = [:]
        var modifierTaps = ModifierTapDetector()
        /// The frontmost app is ignored (or shortcuts are being recorded): shortcuts pass through.
        var passThrough = false
        var hyperEnabled = false
        var hyperTapSendsEscape = false
        var hyperHeld = false
        var hyperUsed = false
        var instantSpaces = false
    }

    /// Events Salad posts itself (e.g. a fallback ⌃→) carry this in their user data, so the tap
    /// passes them straight through.
    public static let syntheticMarker: Int64 = 0x5A1AD

    /// Caps Lock is remapped to F18 for the Hyper key.
    static let hyperKeyCode: CGKeyCode = 79

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let onKey: @Sendable (KeyInput) -> Void
    private let onShortcut: @Sendable (Int) -> Void
    private let onSpaceSwitch: @Sendable (Bool) -> Void
    private var port: CFMachPort?
    private var mousePort: CFMachPort?
    private var thread: Thread?

    /// - Parameters:
    ///   - onKey: Called on the tap thread for every key press and release a mode captures.
    ///   - onShortcut: Called on the tap thread with the id of a shortcut that fired.
    ///   - onSpaceSwitch: Called on the tap thread for ⌃← (`false`) and ⌃→ (`true`) while instant
    ///     Space switching is on.
    public init(
        onKey: @escaping @Sendable (KeyInput) -> Void, onShortcut: @escaping @Sendable (Int) -> Void,
        onSpaceSwitch: @escaping @Sendable (Bool) -> Void = { _ in }
    ) {
        self.onKey = onKey
        self.onShortcut = onShortcut
        self.onSpaceSwitch = onSpaceSwitch
    }

    /// Takes over ⌃← and ⌃→ for instant Space switching (PLAN.md §4.10).
    public func setInstantSpaces(_ enabled: Bool) {
        state.withLock { $0.instantSpaces = enabled }
    }

    public var isRunning: Bool { port != nil }

    /// Whether key presses are currently being captured for a mode.
    public var isCapturing: Bool {
        get { state.withLock { $0.swallow.isCapturing } }
        set { state.withLock { $0.swallow.isCapturing = newValue } }
    }

    /// The shortcuts to listen for, by id.
    public func setShortcuts(chords: [Chord: Int], modifierTaps: [ModifierTapDetector.Target]) {
        state.withLock {
            $0.chords = chords
            $0.modifierTaps.targets = modifierTaps
        }
    }

    /// Lets shortcuts through to apps (frontmost app ignored, or recording a new shortcut).
    public func setPassThrough(_ passThrough: Bool) {
        state.withLock { $0.passThrough = passThrough }
    }

    public func setHyperKey(enabled: Bool, tapSendsEscape: Bool) {
        state.withLock {
            $0.hyperEnabled = enabled
            $0.hyperTapSendsEscape = tapSendsEscape
            if !enabled { $0.hyperHeld = false }
        }
    }

    /// Captures the next press of `keyCode` within `duration`, even though no mode is active.
    public func arm(keyCode: CGKeyCode, for duration: Duration) {
        let (seconds, attoseconds) = duration.components
        let nanos = UInt64(seconds) * 1_000_000_000 + UInt64(attoseconds / 1_000_000_000)
        let deadline = DispatchTime.now().uptimeNanoseconds + nanos
        state.withLock { $0.swallow.arm(keyCode: keyCode, until: deadline) }
    }

    public func disarm() {
        state.withLock { $0.swallow.disarm() }
    }

    /// Creates the taps. Fails (returns `false`) until Salad has Accessibility permission.
    @discardableResult
    public func start() -> Bool {
        guard port == nil else { return true }
        let me = Unmanaged.passUnretained(self).toOpaque()

        let keyMask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: keyMask, callback: keyTapCallback, userInfo: me)
        else {
            Log.input.error("Could not create the key tap (Accessibility permission missing?)")
            return false
        }
        self.port = port

        let mouseMask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue) | (1 << CGEventType.scrollWheel.rawValue)
        let mousePort = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mouseMask, callback: mouseTapCallback, userInfo: me)
        self.mousePort = mousePort

        // The ports and their run loop sources are handed to the tap thread and only used there.
        let ports = [port, mousePort].compactMap { $0 }
        let handoff = TapHandoff(ports: ports, sources: ports.map { CFMachPortCreateRunLoopSource(nil, $0, 0) })
        let thread = Thread {
            for source in handoff.sources { CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes) }
            for port in handoff.ports { CGEvent.tapEnable(tap: port, enable: true) }
            CFRunLoopRun()
        }
        thread.name = "Salad key tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        self.thread = thread

        Log.input.info("Key tap started")
        return true
    }

    // MARK: Callbacks (tap thread)

    fileprivate func handleKey(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            Log.input.warning("Key tap was disabled by macOS (\(type.rawValue, privacy: .public)); re-enabled")
            return Unmanaged.passUnretained(event)
        case .flagsChanged:
            return handleFlagsChanged(event)
        case .keyDown, .keyUp:
            return handleKeyEvent(event, isDown: type == .keyDown)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func handleFlagsChanged(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        let now = DispatchTime.now().uptimeNanoseconds
        let fired = state.withLock { state -> Int? in
            let target = state.modifierTaps.flagsChanged(keyCode: keyCode, flags: flags, now: now)
            return state.passThrough ? nil : target?.id
        }
        if let fired { onShortcut(fired) }
        return Unmanaged.passUnretained(event)
    }

    private enum KeyDecision {
        case pass
        case swallow
        case swallowAndDeliver(KeyInput)
        case shortcut(Int)
        case spaceSwitch(toRight: Bool)
        case hyperReleasedAlone
    }

    private func handleKeyEvent(_ event: CGEvent, isDown: Bool) -> Unmanaged<CGEvent>? {
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker {
            return Unmanaged.passUnretained(event)
        }
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let isRepeat = isDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let now = DispatchTime.now().uptimeNanoseconds
        let originalFlags = event.flags

        let (decision, flags) = state.withLock { state -> (KeyDecision, CGEventFlags) in
            // The Hyper key itself is never seen by apps.
            if state.hyperEnabled, keyCode == Self.hyperKeyCode {
                if isDown {
                    if !isRepeat { state.hyperUsed = false }
                    state.hyperHeld = true
                    return (.swallow, originalFlags)
                }
                state.hyperHeld = false
                let alone = !state.hyperUsed && state.hyperTapSendsEscape
                return (alone ? .hyperReleasedAlone : .swallow, originalFlags)
            }
            var flags = originalFlags
            if state.hyperHeld {
                // On key down and key up alike, so apps see a consistent ⌃⌥⇧⌘ press.
                flags = flags.union(ModifierSet.hyper.cgFlags)
                state.hyperUsed = true
            }
            if isDown { state.modifierTaps.cancel() }

            // ⌃← / ⌃→: instant Space switching, when on and no mode is reading keys.
            if state.instantSpaces, isDown, !state.passThrough, !state.swallow.isCapturing,
                keyCode == 123 || keyCode == 124, ModifierSet(cgFlags: flags) == [.control]
            {
                state.swallow.markSwallowed(keyCode)
                return (isRepeat ? .swallow : .spaceSwitch(toRight: keyCode == 124), flags)
            }

            // Salad's own shortcuts, in any mode or none.
            if isDown, !isRepeat, !state.passThrough,
                let id = state.chords[Chord(keyCode: keyCode, modifiers: ModifierSet(cgFlags: flags))]
            {
                state.swallow.markSwallowed(keyCode)
                return (.shortcut(id), flags)
            }

            guard state.swallow.shouldSwallow(keyCode: keyCode, isDown: isDown, now: now) else {
                return (.pass, flags)
            }
            guard state.swallow.isCapturing || isDown else { return (.swallow, flags) }
            return (
                .swallowAndDeliver(KeyInput(keyCode: keyCode, flags: flags, isRepeat: isRepeat, isDown: isDown)), flags
            )
        }

        if flags != originalFlags { event.flags = flags }

        switch decision {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        case .swallowAndDeliver(let key):
            onKey(key)
            return nil
        case .shortcut(let id):
            onShortcut(id)
            return nil
        case .spaceSwitch(let toRight):
            onSpaceSwitch(toRight)
            return nil
        case .hyperReleasedAlone:
            Self.postEscape()
            return nil
        }
    }

    fileprivate func handleMouse(type: CGEventType) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let mousePort { CGEvent.tapEnable(tap: mousePort, enable: true) }
            return
        }
        state.withLock { $0.modifierTaps.cancel() }
    }

    private static func postEscape() {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            CGEvent(keyboardEventSource: source, virtualKey: KeyCode.escape, keyDown: down)?.post(tap: .cghidEventTap)
        }
    }
}

private struct TapHandoff: @unchecked Sendable {
    let ports: [CFMachPort]
    let sources: [CFRunLoopSource]
}

private func keyTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<KeyTap>.fromOpaque(userInfo).takeUnretainedValue().handleKey(type: type, event: event)
}

private func mouseTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let userInfo { Unmanaged<KeyTap>.fromOpaque(userInfo).takeUnretainedValue().handleMouse(type: type) }
    return Unmanaged.passUnretained(event)
}
