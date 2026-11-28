// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox
import IOKit

/// Secure Input (password fields, some terminals) hides keystrokes from event taps
/// (PLAN.md §4.2). Phase 1 refuses to start a mode while it's on; Phase 5 adds the fallback.
public enum SecureInput {
    public static var isEnabled: Bool { IsSecureEventInputEnabled() }
}

extension SecureInput {
    /// The process that turned Secure Input on, if macOS says (PLAN.md §4.2, "SecureInput").
    public static var ownerPID: pid_t? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard
            let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [[String: Any]]
        else { return nil }
        for user in users {
            if let pid = user["kCGSSessionSecureInputPID"] as? Int { return pid_t(pid) }
        }
        return nil
    }
}
