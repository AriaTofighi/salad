// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import ApplicationServices
import Observation

/// Tracks whether Salad has Accessibility permission, and keeps checking while asked to (PLAN.md §4.1).
///
/// macOS sends no notification when the user grants access in System Settings,
/// so `startMonitoring()` polls the trust state until the observer stops it.
@MainActor
@Observable
public final class AccessibilityPermission {
    /// Current trust state. Observable from SwiftUI; AppKit callers can use `onChange`.
    public private(set) var isGranted: Bool

    /// Called on the main actor whenever `isGranted` flips.
    @ObservationIgnored public var onChange: (@MainActor (Bool) -> Void)?

    @ObservationIgnored private let check: @MainActor () -> Bool
    @ObservationIgnored private var timer: Timer?

    /// - Parameter check: Injected for tests. Defaults to the real system check.
    public init(check: @escaping @MainActor () -> Bool = { AXIsProcessTrusted() }) {
        self.check = check
        self.isGranted = check()
    }

    /// Re-reads the trust state and reports a change if there is one.
    public func refresh() {
        let granted = check()
        guard granted != isGranted else { return }
        isGranted = granted
        Log.permissions.info("Accessibility permission \(granted ? "granted" : "revoked", privacy: .public)")
        onChange?(granted)
    }

    /// Polls every `interval` seconds until `stopMonitoring()`.
    public func startMonitoring(interval: TimeInterval = 1.0) {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    public func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    public var isMonitoring: Bool { timer != nil }

    /// Shows the system prompt that adds Salad to the Accessibility list.
    /// The key is spelled out because the imported `kAXTrustedCheckOptionPrompt`
    /// global is not concurrency-safe under Swift 6.
    public func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Opens System Settings → Privacy & Security → Accessibility.
    public func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
