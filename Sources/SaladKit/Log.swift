// SPDX-License-Identifier: GPL-3.0-or-later

import os

/// One `Logger` per subsystem, all under the app's bundle identifier.
/// View with: `log stream --predicate 'subsystem == "io.github.ariatofighi.salad"'`.
public enum Log {
    public static let app = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")
    public static let permissions = Logger(subsystem: AppInfo.bundleIdentifier, category: "permissions")
    public static let input = Logger(subsystem: AppInfo.bundleIdentifier, category: "input")
    public static let ax = Logger(subsystem: AppInfo.bundleIdentifier, category: "ax")
    public static let overlay = Logger(subsystem: AppInfo.bundleIdentifier, category: "overlay")
    public static let actions = Logger(subsystem: AppInfo.bundleIdentifier, category: "actions")
    public static let modes = Logger(subsystem: AppInfo.bundleIdentifier, category: "modes")
}
