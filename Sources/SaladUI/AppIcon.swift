// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// An app's icon beside its name, as in Finder and System Settings lists.
struct AppNameLabel: View {
    let bundleID: String
    let name: String

    var body: some View {
        HStack(spacing: 8) {
            AppIcon(bundleID: bundleID)
            Text(name)
        }
    }
}

/// A small icon for an app, or a generic app icon when it isn't installed.
struct AppIcon: View {
    let bundleID: String
    var size: CGFloat = 18

    var body: some View {
        Image(nsImage: Self.icon(for: bundleID))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor private static func icon(for bundleID: String) -> NSImage {
        if let icon = cache[bundleID] { return icon }
        let icon =
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
                NSWorkspace.shared.icon(forFile: $0.path)
            } ?? NSWorkspace.shared.icon(for: .application)
        cache[bundleID] = icon
        return icon
    }
}
