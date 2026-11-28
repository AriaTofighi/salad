// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import Foundation
import SaladKit
import os

/// Switches on the accessibility tree of Chromium, Electron and CEF apps (PLAN.md §4.3,
/// "Chromium/Electron enablement" and "Warm-up").
///
/// These apps only build their tree when an assistive app asks, by setting
/// `AXManualAccessibility` on the application element. Doing it as soon as the app becomes
/// active gives Chromium time to build the tree in the background, so the first hotkey press
/// already finds everything. It's done once per process.
public final class AccessibilityEnabler: Sendable {
    private let pool: AXWorkerPool
    private let enabled = OSAllocatedUnfairLock(initialState: Set<pid_t>())
    /// Apps where Salad turned on `AXEnhancedUserInterface`, so it can be turned off on quit.
    private let enhanced = OSAllocatedUnfairLock(initialState: Set<pid_t>())

    public init(pool: AXWorkerPool) {
        self.pool = pool
    }

    /// Enables accessibility for `pid` if its profile needs it and it isn't on yet.
    /// - Returns: `true` if this call just switched it on (the tree may still be building).
    @discardableResult
    public func prepare(pid: pid_t, profile: AppProfile) -> Bool {
        guard profile.setsManualAccessibility || profile.setsEnhancedUserInterface else { return false }
        let isNew = enabled.withLock { $0.insert(pid).inserted }
        guard isNew else { return false }

        let manual = profile.setsManualAccessibility
        let alwaysEnhanced = profile.setsEnhancedUserInterface
        // Chrome and other Chromium browsers don't support AXManualAccessibility (Electron does);
        // they turn their tree on through AXEnhancedUserInterface instead. Used as the fallback
        // unless a quirk forbids it.
        let enhancedAllowed = profile.quirk.enhancedUserInterface ?? true
        let name = profile.bundleID ?? "pid \(pid)"
        let enhancedSet = enhanced
        pool.perform(pid: pid) {
            let app = AXElement.application(pid: pid)
            app.setMessagingTimeout(0.5)
            var useEnhanced = alwaysEnhanced
            if manual {
                let status = app.set("AXManualAccessibility", to: kCFBooleanTrue)
                Log.ax.info(
                    "AXManualAccessibility on \(name, privacy: .public): \(status == .success ? "ok" : "error \(status.rawValue)", privacy: .public)"
                )
                if status == .attributeUnsupported, enhancedAllowed { useEnhanced = true }
            }
            if useEnhanced {
                let status = app.set("AXEnhancedUserInterface", to: kCFBooleanTrue)
                if status == .success { _ = enhancedSet.withLock { $0.insert(pid) } }
                Log.ax.info(
                    "AXEnhancedUserInterface on \(name, privacy: .public): \(status == .success ? "ok" : "error \(status.rawValue)", privacy: .public)"
                )
            }
        }
        return true
    }

    /// Turns `AXEnhancedUserInterface` back off everywhere Salad turned it on (PLAN.md §8).
    /// Call when Salad quits: left on, it slows some apps' window animations.
    public func restoreAll() {
        let pids = enhanced.withLock { set in
            defer { set.removeAll() }
            return set
        }
        for pid in pids {
            let app = AXElement.application(pid: pid)
            app.setMessagingTimeout(0.2)
            app.set("AXEnhancedUserInterface", to: kCFBooleanFalse)
        }
        if !pids.isEmpty { Log.ax.info("Restored AXEnhancedUserInterface in \(pids.count, privacy: .public) apps") }
    }

    public func isEnabled(pid: pid_t) -> Bool {
        enabled.withLock { $0.contains(pid) }
    }

    /// Forgets a process that quit (its pid may be reused).
    public func forget(pid: pid_t) {
        _ = enabled.withLock { $0.remove(pid) }
        _ = enhanced.withLock { $0.remove(pid) }
    }
}
