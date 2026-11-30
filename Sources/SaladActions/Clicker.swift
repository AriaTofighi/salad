// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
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

    /// Maximum time after requesting a click during which a mouse fallback is still safe.
    static let fallbackTimeLimit: Duration = .milliseconds(500)

    /// On-screen window metadata used to verify what actually sits under a fallback click point.
    struct ScreenWindow: Equatable, Sendable {
        let pid: pid_t
        let windowID: CGWindowID
        let frame: CGRect
        let layer: Int
    }

    private struct ValidatedTarget: Sendable {
        let windowID: CGWindowID?
    }

    /// A left click. `AXPress` is tried first where it fits (no cursor movement). It's fired on
    /// the app's action queue and never awaited, because a press that opens a menu can block
    /// until the menu closes. If the press fails unambiguously and quickly (e.g. `.actionUnsupported`),
    /// Salad revalidates the target and falls back to a synthetic mouse click.
    private func click(_ target: UIElementSnapshot, pid: pid_t, preferMouse: Bool) -> Method {
        let point = target.frame.center
        let restore = restoresCursor
        let role = target.role

        if target.canPress, !preferMouse {
            let element = target.element
            let startedAt = ContinuousClock.now
            pool.perform(pid: pid, selectingMenuItem: role == "AXMenuItem") {
                let status = element.perform("AXPress")
                guard status != .success else { return }
                let elapsed = ContinuousClock.now - startedAt
                guard Self.shouldFallback(after: status, elapsed: elapsed) else {
                    Log.actions.info(
                        "AXPress returned \(status.rawValue, privacy: .public) on \(role, privacy: .public); skipping mouse fallback"
                    )
                    return
                }
                guard let validated = Self.revalidateTarget(element, at: point) else {
                    Log.actions.info(
                        "AXPress failed (\(status.rawValue, privacy: .public)) on \(role, privacy: .public), but target moved or vanished; skipping mouse fallback"
                    )
                    return
                }
                DispatchQueue.main.async {
                    guard ContinuousClock.now - startedAt <= Self.fallbackTimeLimit else {
                        Log.actions.info(
                            "AXPress fallback timed out before posting mouse click on \(role, privacy: .public)"
                        )
                        return
                    }
                    let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
                    let windows = Self.onScreenWindows()
                    guard
                        Self.isPointOwnedByTarget(
                            point, pid: pid, windowID: validated.windowID, role: role, frontmostPID: frontmostPID,
                            windows: windows, ownPID: ProcessInfo.processInfo.processIdentifier)
                    else {
                        Log.actions.info(
                            "AXPress failed (\(status.rawValue, privacy: .public)) on \(role, privacy: .public), but target is no longer at click point; skipping mouse fallback"
                        )
                        return
                    }
                    Log.actions.info(
                        "AXPress failed (\(status.rawValue, privacy: .public)) on \(role, privacy: .public); clicking instead"
                    )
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

    /// Only retry with a synthetic mouse click on errors that unambiguously mean `AXPress` never
    /// ran (and didn't wait behind a blocked action). Ambiguous errors like `.cannotComplete`
    /// (returned when a menu or modal dialog blocks past the AX timeout) or `.invalidUIElement`
    /// must not trigger a delayed coordinate click.
    static func shouldFallback(after status: AXError, elapsed: Duration) -> Bool {
        guard elapsed <= fallbackTimeLimit else { return false }
        switch status {
        case .actionUnsupported, .notImplemented:
            return true
        default:
            return false
        }
    }

    /// Revalidates that the target still occupies `point` and isn't disabled.
    static func isLiveTargetValid(frame: CGRect?, enabled: Bool?, point: CGPoint) -> Bool {
        guard enabled ?? true, let frame, !frame.isEmpty else { return false }
        return frame.contains(point)
    }

    /// Checks that `point` still belongs to the expected app (and window, when known) and isn't
    /// covered by another window, dialog, or app.
    static func isPointOwnedByTarget(
        _ point: CGPoint,
        pid: pid_t,
        windowID: CGWindowID?,
        role: String,
        frontmostPID: pid_t?,
        windows: [ScreenWindow],
        ownPID: pid_t
    ) -> Bool {
        let maxLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let menuBarLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
        let top = windows.first { window in
            guard window.layer >= 0, window.layer <= maxLayer, !window.frame.isEmpty else { return false }
            if window.pid == ownPID, pid != ownPID { return false }
            if role == "AXMenuBarItem", window.layer == menuBarLayer { return false }
            return window.frame.contains(point)
        }
        if let windowID {
            guard let top else { return false }
            return top.pid == pid && top.windowID == windowID
        }
        if let top {
            return top.pid == pid
        }
        return role == "AXMenuBarItem" && frontmostPID == pid
    }

    private static func revalidateTarget(_ element: AXElement, at point: CGPoint) -> ValidatedTarget? {
        element.setMessagingTimeout(0.15)
        let values = element.values(["AXPosition", "AXSize", "AXEnabled"])
        let frame = AXDecode.point(values[0]).flatMap { origin in
            AXDecode.size(values[1]).map { CGRect(origin: origin, size: $0) }
        }
        guard isLiveTargetValid(frame: frame, enabled: values[2] as? Bool, point: point) else { return nil }
        return ValidatedTarget(windowID: WindowID.of(element))
    }

    private static func onScreenWindows() -> [ScreenWindow] {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return [] }
        return list.compactMap { info in
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                let layer = info[kCGWindowLayer as String] as? Int,
                ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05,
                let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds), !frame.isEmpty
            else { return nil }
            return ScreenWindow(pid: pid, windowID: windowID, frame: frame, layer: layer)
        }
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
