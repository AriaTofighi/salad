// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Darwin
import Foundation
import SaladAX
import SaladKit
@preconcurrency import ScreenCaptureKit

/// Screenshots of single windows, for vision detection (PLAN.md §4.11, "Capture").
///
/// Listing capturable windows (`SCShareableContent`) takes 50–150 ms, so it never runs on the
/// hotkey path: the list is refreshed in the background, and a capture looks its window up by
/// id, refreshing only when the window is new.
public actor WindowCapture {
    public struct Capture: @unchecked Sendable {
        public let image: CGImage
        /// The window's frame in global AX / Quartz coordinates (points).
        public let frame: CGRect
    }

    public enum Failure: Error {
        case noPermission
        case windowNotFound
    }

    private var windows: [CGWindowID: SCWindow] = [:]
    private var lastRefresh: ContinuousClock.Instant?

    public init() {}

    /// Whether Salad may capture the screen (Screen Recording permission).
    public static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows macOS's Screen Recording permission prompt (once; after that, System Settings).
    @discardableResult
    public static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    /// Refreshes the window list; cheap to call often, it skips if refreshed in the last second.
    public func refresh(force: Bool = false) async {
        if !force, let lastRefresh, ContinuousClock.now - lastRefresh < .seconds(1) { return }
        guard Self.hasPermission else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
            lastRefresh = .now
        } catch {
            Log.ax.error("Listing windows for capture failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Captures one window at full pixel density.
    public func capture(windowID: CGWindowID) async throws -> Capture {
        guard Self.hasPermission else { throw Failure.noPermission }
        if windows[windowID] == nil { await refresh(force: true) }
        guard let window = windows[windowID] else { throw Failure.windowNotFound }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        configuration.width = Int(window.frame.width * scale)
        configuration.height = Int(window.frame.height * scale)
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return Capture(image: image, frame: window.frame)
    }
}
