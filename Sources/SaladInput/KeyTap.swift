// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import SaladKit
import os

/// The active key tap (PLAN.md §4.2, input path 2). It passes everything through while idle,
/// and while a mode is capturing it swallows key presses and hands them to `onKey`.
///
/// Runs on its own thread with its own run loop. The callback only takes a lock, updates
/// `SwallowState` and enqueues; nothing slow runs in it, so macOS never disables the tap
/// for being slow. If it does disable the tap anyway, it's re-enabled immediately.
public final class KeyTap: @unchecked Sendable {
    // @unchecked: mutable state is either behind `state`'s lock or only touched on the tap thread
    // after `start()` publishes it.

    private let state = OSAllocatedUnfairLock(initialState: SwallowState())
    private let onKey: @Sendable (KeyInput) -> Void
    private var port: CFMachPort?
    private var thread: Thread?

    /// - Parameter onKey: Called on the tap thread for every swallowed key press and release.
    public init(onKey: @escaping @Sendable (KeyInput) -> Void) {
        self.onKey = onKey
    }

    public var isRunning: Bool { port != nil }

    /// Whether key presses are currently being captured for a mode.
    public var isCapturing: Bool {
        get { state.withLock { $0.isCapturing } }
        set { state.withLock { $0.isCapturing = newValue } }
    }

    /// Captures the next press of `keyCode` within `duration`, even though no mode is active.
    public func arm(keyCode: CGKeyCode, for duration: Duration) {
        let (seconds, attoseconds) = duration.components
        let nanos = UInt64(seconds) * 1_000_000_000 + UInt64(attoseconds / 1_000_000_000)
        let deadline = DispatchTime.now().uptimeNanoseconds + nanos
        state.withLock { $0.arm(keyCode: keyCode, until: deadline) }
    }

    public func disarm() {
        state.withLock { $0.disarm() }
    }

    /// Creates the tap. Fails (returns `false`) until Salad has Accessibility permission.
    @discardableResult
    public func start() -> Bool {
        guard port == nil else { return true }

        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: keyTapCallback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            )
        else {
            Log.input.error("Could not create the key tap (Accessibility permission missing?)")
            return false
        }
        self.port = port

        // The port and its run loop source are handed to the tap thread and only used there.
        let handoff = TapHandoff(port: port, source: CFMachPortCreateRunLoopSource(nil, port, 0))
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), handoff.source, .commonModes)
            CGEvent.tapEnable(tap: handoff.port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "Salad key tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        self.thread = thread

        Log.input.info("Key tap started")
        return true
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            Log.input.warning("Key tap was disabled by macOS (\(type.rawValue, privacy: .public)); re-enabled")
            return Unmanaged.passUnretained(event)

        case .keyDown, .keyUp:
            let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            let isDown = type == .keyDown
            let now = DispatchTime.now().uptimeNanoseconds
            let swallow = state.withLock { $0.shouldSwallow(keyCode: keyCode, isDown: isDown, now: now) }
            if swallow {
                let isRepeat = isDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                onKey(KeyInput(keyCode: keyCode, flags: event.flags, isRepeat: isRepeat, isDown: isDown))
            }
            return swallow ? nil : Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }
}

private struct TapHandoff: @unchecked Sendable {
    let port: CFMachPort
    let source: CFRunLoopSource
}

private func keyTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<KeyTap>.fromOpaque(userInfo).takeUnretainedValue()
    return tap.handle(type: type, event: event)
}
