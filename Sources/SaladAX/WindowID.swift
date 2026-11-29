// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import CoreGraphics
import Darwin

/// Finds the window-server id of an accessibility window (PLAN.md §4.3, "AX window ↔ CGWindowID").
///
/// The public accessibility API doesn't expose it; `_AXUIElementGetWindow` does, and is used by
/// most macOS window utilities. It's looked up at runtime, so a missing symbol just means
/// vision can't run, not a crash.
public enum WindowID {
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static let getWindow: GetWindow? = {
        guard let handle = dlopen(nil, RTLD_LAZY), let pointer = dlsym(handle, "_AXUIElementGetWindow") else {
            return nil
        }
        return unsafeBitCast(pointer, to: GetWindow.self)
    }()

    public static func of(_ window: AXElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var id: CGWindowID = 0
        return getWindow(window.ref, &id) == .success && id != 0 ? id : nil
    }
}
