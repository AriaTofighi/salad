// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import CoreGraphics
import Foundation
import SaladAX
import SaladKit
import os

/// Performs actions on elements (PLAN.md §4.7).
public final class Clicker: Sendable {
    /// How an action was carried out. Only a mouse click can be turned into a double-click.
    public enum Method: Sendable {
        case accessibility
        case mouse
    }

    private let pool: AXWorkerPool

    private let restore: OSAllocatedUnfairLock<Bool>

    /// Put the cursor back where it was after a synthetic click.
    public var restoresCursor: Bool {
        get { restore.withLock { $0 } }
        set { restore.withLock { $0 = newValue } }
    }

    public init(pool: AXWorkerPool, restoresCursor: Bool = true) {
        self.pool = pool
        self.restore = OSAllocatedUnfairLock(initialState: restoresCursor)
    }

    /// Performs `action` on `target` without waiting for the app to handle it.
    @discardableResult
    /// - Parameter preferMouse: Click with the mouse even where `AXPress` exists (app quirk).
    public func perform(
        _ action: ClickAction, on target: UIElementSnapshot, pid: pid_t, preferMouse: Bool = false
    ) -> Method {
        let point = target.frame.center
        switch action {
        case .click:
            return click(target, pid: pid, preferMouse: preferMouse)
        case .doubleClick:
            // The first click already happened; this sends the second one of the pair.
            Self.mouse(at: point, button: .left, clickState: 2, flags: [], restore: restoresCursor)
            return .mouse
        case .rightClick:
            Self.mouse(at: point, button: .right, clickState: 1, flags: [], restore: restoresCursor)
            return .mouse
        case .commandClick:
            Self.mouse(at: point, button: .left, clickState: 1, flags: .maskCommand, restore: restoresCursor)
            return .mouse
        case .hover:
            Self.move(to: point)
            return .mouse
        case .drag:
            // The drop needs a second target; the mode controller calls `drag(from:to:)`.
            return .mouse
        case .focus:
            let element = target.element
            let role = target.role
            pool.perform(pid: pid) {
                let status = element.set("AXFocused", to: kCFBooleanTrue)
                if status != .success {
                    Log.actions.info("Couldn't focus \(role, privacy: .public) (\(status.rawValue, privacy: .public))")
                }
            }
            return .accessibility
        }
    }

    /// A left click. `AXPress` is tried first where it fits (no cursor movement). It's fired on
    /// the app's action queue and never awaited, because a press that opens a menu can block
    /// until the menu closes. If the press fails, Salad falls back to a synthetic mouse click.
    private func click(_ target: UIElementSnapshot, pid: pid_t, preferMouse: Bool) -> Method {
        let point = target.frame.center
        let restore = restoresCursor
        let role = target.role

        if target.canPress, !preferMouse {
            let element = target.element
            pool.perform(pid: pid) {
                let status = element.perform("AXPress")
                guard status != .success else { return }
                Log.actions.info(
                    "AXPress failed (\(status.rawValue, privacy: .public)) on \(role, privacy: .public); clicking instead"
                )
                DispatchQueue.main.async {
                    Self.mouse(at: point, button: .left, clickState: 1, flags: [], restore: restore)
                }
            }
            return .accessibility
        }

        if role == "AXTextField" || role == "AXTextArea" || role == "AXComboBox" {
            let element = target.element
            pool.perform(pid: pid) {
                element.set("AXFocused", to: kCFBooleanTrue)
            }
        }
        Self.mouse(at: point, button: .left, clickState: 1, flags: [], restore: restore)
        return .mouse
    }

    // MARK: Synthetic events

    /// Posts a click at `point` (global AX / Quartz coordinates, which `CGEvent` uses too).
    /// `clickState` 2 makes it the second click of a double-click.
    public static func mouse(
        at point: CGPoint, button: CGMouseButton, clickState: Int64, flags: CGEventFlags, restore: Bool
    ) {
        let original = CGEvent(source: nil)?.location
        let source = CGEventSource(stateID: .hidSystemState)
        let (down, up): (CGEventType, CGEventType) =
            button == .right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)

        if let move = CGEvent(
            mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: button)
        {
            move.flags = []
            move.post(tap: .cghidEventTap)
        }
        for type in [down, up] {
            guard
                let event = CGEvent(
                    mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
            else { continue }
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            // Only the modifiers asked for: typed label letters must not leak in.
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }

        guard restore, let original else { return }
        // Some apps read the cursor position after the event arrives; wait before moving it back.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(40)) {
            CGWarpMouseCursorPosition(original)
        }
    }

    /// Drags from `start` to `end` with the left button, in small steps so apps see a real drag.
    public static func drag(from start: CGPoint, to end: CGPoint) async {
        let source = CGEventSource(stateID: .hidSystemState)
        func post(_ type: CGEventType, _ point: CGPoint) {
            guard
                let event = CGEvent(
                    mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            else { return }
            event.flags = []
            event.post(tap: .cghidEventTap)
        }
        post(.mouseMoved, start)
        post(.leftMouseDown, start)
        try? await Task.sleep(for: .milliseconds(60))
        let steps = 14
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
            try? await Task.sleep(for: .milliseconds(12))
        }
        try? await Task.sleep(for: .milliseconds(60))
        post(.leftMouseUp, end)
    }

    /// Moves the pointer to `point` and leaves it there.
    public static func move(to point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        let source = CGEventSource(stateID: .hidSystemState)
        if let move = CGEvent(
            mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
        {
            move.flags = []
            move.post(tap: .cghidEventTap)
        }
    }
}
