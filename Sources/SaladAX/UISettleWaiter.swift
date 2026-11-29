// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import Foundation
import SaladKit

/// Waits for an app to finish reacting to a click, for the click chain (PLAN.md §4.7).
///
/// Listens for the app's accessibility notifications (a menu opening, windows or elements
/// appearing, layout or focus changing) and returns once they've been quiet for a moment, or
/// after a time limit. It never waits on the click itself: a press that opens a menu doesn't
/// return until the menu closes.
@MainActor
public enum UISettleWaiter {
    public struct Outcome: Sendable, Equatable {
        public var menuOpened = false
        /// Whether the app reported any change at all.
        public var changed = false
    }

    static let notifications = [
        "AXMenuOpened", "AXCreated", "AXLayoutChanged", "AXFocusedUIElementChanged", "AXWindowCreated",
        "AXFocusedWindowChanged", "AXSheetCreated",
    ]

    /// - Parameters:
    ///   - quiet: How long without notifications counts as settled.
    ///   - timeout: Give up waiting after this long.
    public static func wait(
        pid: pid_t, quiet: Duration = .milliseconds(60), timeout: Duration = .milliseconds(320)
    ) async -> Outcome {
        let box = Box()
        var observer: AXObserver?
        guard AXObserverCreate(pid, observerCallback, &observer) == .success, let observer else {
            try? await Task.sleep(for: timeout)
            return Outcome()
        }
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.1)
        let refcon = Unmanaged.passUnretained(box).toOpaque()
        for name in notifications {
            AXObserverAddNotification(observer, app.ref, name as CFString, refcon)
        }
        let source = AXObserverGetRunLoopSource(observer)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        defer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            for name in notifications { AXObserverRemoveNotification(observer, app.ref, name as CFString) }
        }

        let start = ContinuousClock.now
        while ContinuousClock.now - start < timeout {
            try? await Task.sleep(for: .milliseconds(15))
            if let last = box.lastEvent, ContinuousClock.now - last >= quiet { break }
        }
        return box.outcome
    }

    /// Collects notifications; only touched on the main thread, where the observer delivers.
    @MainActor
    final class Box {
        var outcome = Outcome()
        var lastEvent: ContinuousClock.Instant?

        func record(_ name: String) {
            outcome.changed = true
            if name == "AXMenuOpened" { outcome.menuOpened = true }
            lastEvent = .now
        }
    }
}

private func observerCallback(
    _ observer: AXObserver, _ element: AXUIElement, _ name: CFString, _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    // The observer's run loop source is on the main run loop, so this runs on the main thread.
    let address = UInt(bitPattern: refcon)
    let notification = name as String
    MainActor.assumeIsolated {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return }
        Unmanaged<UISettleWaiter.Box>.fromOpaque(pointer).takeUnretainedValue().record(notification)
    }
}
