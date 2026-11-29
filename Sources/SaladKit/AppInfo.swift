// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Static facts about the running build.
public enum AppInfo {
    /// Must match `CFBundleIdentifier` in `Resources/Info.plist`.
    /// macOS ties permissions to it, so it must never change after the first release.
    public static let bundleIdentifier = "io.github.ariatofighi.salad"

    public static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    public static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// True when running from a real `.app` bundle (permissions only stick to bundles).
    public static var isBundled: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }
}
