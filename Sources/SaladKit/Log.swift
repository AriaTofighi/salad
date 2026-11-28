// SPDX-License-Identifier: GPL-3.0-or-later

import os

/// One `Logger` per subsystem, all under the app's bundle identifier.
/// View with: `log stream --predicate 'subsystem == "app.salad.Salad"'`.
public enum Log {
    public static let app = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")
    public static let permissions = Logger(subsystem: AppInfo.bundleIdentifier, category: "permissions")
}
