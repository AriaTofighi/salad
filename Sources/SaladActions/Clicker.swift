// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import CoreGraphics
import Foundation
import SaladAX
import SaladKit

/// Clicks elements (PLAN.md §4.7). Phase 1 does left clicks; the full action set is Phase 2.
public final class Clicker: Sendable {
    private let pool: AXWorkerPool

    /// Put the cursor back where it was after a synthetic click.
    public let restoresCursor: Bool

    public init(pool: AXWorkerPool, restoresCursor: Bool = true) {
        self.pool = pool
        self.restoresCursor = restoresCursor
    }

    /// Clicks `target` without waiting for the app to finish handling it.
    ///
    /// `AXPress` is tried first where it fits (no cursor movement). It's fired on the app's
    /// action queue and never awaited, because a press that opens a menu can block until the
    /// menu closes. If the press fails, Salad falls back to a synthetic mouse click.
    public func click(_ target: UIElementSnapshot, pid: pid_t) {
        let point = target.frame.center
        let restore = restoresCursor
        let role = target.role

        if target.canPress {
            let element = target.element
            pool.perform(pid: pid) {
                let status = element.perform("AXPress")
                guard status != .success else { return }
                Log.actions.info(
                    "AXPress failed (\(status.rawValue, privacy: .public)) on \(role, privacy: .public); clicking instead"
                )
                DispatchQueue.main.async { Self.mouseClick(at: point, restoreCursor: restore) }
            }
            return
        }

        if role == "AXTextField" || role == "AXTextArea" || role == "AXComboBox" {
            let element = target.element
            pool.perform(pid: pid) {
                element.set("AXFocused", to: kCFBooleanTrue)
            }
        }
        Self.mouseClick(at: point, restoreCursor: restore)
    }

    /// Posts a left click at `point` (global AX / Quartz coordinates, which `CGEvent` uses too).
    public static func mouseClick(at point: CGPoint, restoreCursor: Bool) {
        let original = CGEvent(source: nil)?.location
        let source = CGEventSource(stateID: .hidSystemState)

        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            guard
                let event = CGEvent(
                    mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            else { continue }
            // Typed label letters must not turn this into a modified click.
            event.flags = []
            event.post(tap: .cghidEventTap)
        }

        guard restoreCursor, let original else { return }
        // Some apps read the cursor position after the event arrives; wait before moving it back.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(40)) {
            CGWarpMouseCursorPosition(original)
        }
    }
}
