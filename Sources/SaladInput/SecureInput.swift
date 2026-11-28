// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

/// Secure Input (password fields, some terminals) hides keystrokes from event taps
/// (PLAN.md §4.2). Phase 1 refuses to start a mode while it's on; Phase 5 adds the fallback.
public enum SecureInput {
    public static var isEnabled: Bool { IsSecureEventInputEnabled() }
}
