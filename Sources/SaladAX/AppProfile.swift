// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import SaladKit
import os

/// How Salad finds elements in web content (PLAN.md F7).
public enum DetectionMode: String, Codable, Sendable, CaseIterable {
    /// One predicate query per kind of control (links, buttons, fields…): fast on big pages.
    case fast
    /// A full tree walk: slower, but also finds clickable elements with no control role.
    case exhaustive
}

/// What an app is built with, which decides whether its accessibility must be switched on.
public enum AppEngine: String, Sendable {
    case native
    /// Chrome, Edge, Brave, Arc and other Chromium browsers.
    case chromium
    /// Electron apps: VS Code, Slack, Discord, Notion, Obsidian…
    case electron
    /// Chromium Embedded Framework apps: Spotify, Steam…
    case cef

    /// Chromium-based apps build their accessibility tree only when asked (PLAN.md §4.3).
    public var needsAccessibilitySwitch: Bool { self != .native }
}

/// Per-app overrides from `quirks.json` (PLAN.md X12). Every field is optional; missing ones
/// use the engine's defaults.
public struct AppQuirk: Codable, Sendable, Equatable {
    /// Set `AXManualAccessibility` (default: yes for Chromium, Electron and CEF apps).
    public var manualAccessibility: Bool?
    /// Also set `AXEnhancedUserInterface`. Last resort: it slows window animations and can
    /// confuse window managers, so it's only used when an app needs it.
    public var enhancedUserInterface: Bool?
    public var detection: DetectionMode?
    /// Click with the mouse even where `AXPress` exists (for apps that ignore presses).
    public var preferMouseClicks: Bool?
    public var note: String?

    public init(
        manualAccessibility: Bool? = nil, enhancedUserInterface: Bool? = nil, detection: DetectionMode? = nil,
        preferMouseClicks: Bool? = nil, note: String? = nil
    ) {
        self.manualAccessibility = manualAccessibility
        self.enhancedUserInterface = enhancedUserInterface
        self.detection = detection
        self.preferMouseClicks = preferMouseClicks
        self.note = note
    }
}

/// The shape of `Resources/quirks.json`.
public struct QuirksFile: Codable, Sendable {
    public var version: Int
    /// Keyed by bundle identifier. A key ending in `*` matches every bundle id with that prefix.
    public var apps: [String: AppQuirk]
}

/// Everything Salad knows about how to handle one app.
public struct AppProfile: Sendable, Equatable {
    public let bundleID: String?
    public let engine: AppEngine
    public let quirk: AppQuirk

    public var setsManualAccessibility: Bool { quirk.manualAccessibility ?? engine.needsAccessibilitySwitch }
    public var setsEnhancedUserInterface: Bool { quirk.enhancedUserInterface ?? false }
    public var detection: DetectionMode { quirk.detection ?? .fast }
    public var prefersMouseClicks: Bool { quirk.preferMouseClicks ?? false }
}

/// Builds and caches `AppProfile`s.
public final class AppProfiles: Sendable {
    private let quirks: [String: AppQuirk]
    private let cache = OSAllocatedUnfairLock(initialState: [String: AppEngine]())

    public init(quirks: [String: AppQuirk]) {
        self.quirks = quirks
    }

    /// Loads `quirks.json` from the app bundle's resources.
    public static func loadBundled() -> AppProfiles {
        guard let url = Bundle.main.url(forResource: "quirks", withExtension: "json") else {
            Log.ax.notice("No quirks.json in the app bundle; using engine defaults only")
            return AppProfiles(quirks: [:])
        }
        do {
            let file = try JSONDecoder().decode(QuirksFile.self, from: Data(contentsOf: url))
            return AppProfiles(quirks: file.apps)
        } catch {
            Log.ax.error("quirks.json is invalid: \(error.localizedDescription, privacy: .public)")
            return AppProfiles(quirks: [:])
        }
    }

    public func profile(bundleID: String?, bundleURL: URL?) -> AppProfile {
        let engine: AppEngine
        if let path = bundleURL?.path {
            engine = cache.withLock { cached in
                if let known = cached[path] { return known }
                let detected = Self.detectEngine(bundleURL: URL(fileURLWithPath: path))
                cached[path] = detected
                return detected
            }
        } else {
            engine = .native
        }
        return AppProfile(bundleID: bundleID, engine: engine, quirk: quirk(for: bundleID))
    }

    @MainActor
    public func profile(for app: NSRunningApplication) -> AppProfile {
        profile(bundleID: app.bundleIdentifier, bundleURL: app.bundleURL)
    }

    /// Exact bundle id first, then the longest matching `prefix*` key.
    public func quirk(for bundleID: String?) -> AppQuirk {
        guard let bundleID else { return AppQuirk() }
        if let exact = quirks[bundleID] { return exact }
        let prefixMatch = quirks.keys
            .filter { $0.hasSuffix("*") && bundleID.hasPrefix(String($0.dropLast())) }
            .max { $0.count < $1.count }
        return prefixMatch.flatMap { quirks[$0] } ?? AppQuirk()
    }

    /// Looks inside `Contents/Frameworks` for the tell-tale frameworks.
    static func detectEngine(bundleURL: URL) -> AppEngine {
        let frameworks = bundleURL.appendingPathComponent("Contents/Frameworks")
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: frameworks.path) else { return .native }
        if names.contains("Electron Framework.framework") { return .electron }
        if names.contains("Chromium Embedded Framework.framework") { return .cef }
        // Chromium browsers ship "<Name> Framework.framework" with Chromium's graphics libraries.
        for name in names where name.hasSuffix(" Framework.framework") {
            let libraries = frameworks.appendingPathComponent(name).appendingPathComponent("Versions/Current/Libraries")
            if FileManager.default.fileExists(atPath: libraries.appendingPathComponent("libvk_swiftshader.dylib").path)
                || FileManager.default.fileExists(atPath: libraries.appendingPathComponent("libEGL.dylib").path)
            {
                return .chromium
            }
        }
        return .native
    }
}
