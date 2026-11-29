// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreGraphics
import Darwin
import SaladKit

/// Switches desktops (Spaces) without the slide animation (PLAN.md §4.10). Experimental, opt-in.
///
/// The Dock finishes a three-finger swipe instantly when it ends with a very high velocity.
/// This posts such a swipe: three pairs of events (began, changed, ended), each a Dock-control
/// event (type 30, dock-swipe HID type 23, horizontal motion) plus an almost empty gesture
/// event (type 29) the Dock's gesture state machine expects alongside it. The field numbers are
/// undocumented but have been stable since three-finger swipes arrived; the technique is the one
/// used by open-source tools such as `iss` (0BSD). No SIP changes, no Dock injection.
///
/// macOS 27 changed the event format; until Salad supports the new one, `isSupported` is false
/// there and the keys pass through to macOS as usual.
public enum InstantSpaceSwitch {
    public static var isSupported: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27
    }

    // Undocumented CGEvent fields and values.
    static let typeField: UInt32 = 55
    static let hidTypeField: UInt32 = 110
    static let swipeMotionField: UInt32 = 123
    static let phaseField: UInt32 = 132
    static let flagBitsField: UInt32 = 135
    static let scrollYField: UInt32 = 119
    static let zoomDeltaXField: UInt32 = 139
    static let velocityXField: UInt32 = 129
    static let velocityYField: UInt32 = 130

    static let gestureEventType: Int64 = 29
    static let dockControlEventType: Int64 = 30
    static let dockSwipeHIDType: Int64 = 23
    static let horizontalMotion: Int64 = 1
    static let phases: [Int64] = [1, 2, 4]  // began, changed, ended
    static let endVelocity = 400.0

    /// Posts an instant swipe toward the desktop on the right (`toRight`) or left.
    /// - Returns: `false` if an event couldn't be created.
    @discardableResult
    public static func post(toRight: Bool) -> Bool {
        for phase in phases {
            guard let dock = dockEvent(toRight: toRight, phase: phase), let companion = CGEvent(source: nil) else {
                return false
            }
            set(companion, typeField, gestureEventType)
            dock.post(tap: .cgSessionEventTap)
            companion.post(tap: .cgSessionEventTap)
        }
        return true
    }

    /// The integer form of the direction flag: the bit pattern of the smallest float, signed.
    static func directionFlag(toRight: Bool) -> Int64 {
        let tiny = toRight ? Float.leastNonzeroMagnitude : -Float.leastNonzeroMagnitude
        return Int64(Int32(bitPattern: tiny.bitPattern))
    }

    private static func dockEvent(toRight: Bool, phase: Int64) -> CGEvent? {
        guard let event = CGEvent(source: nil) else { return nil }
        set(event, typeField, dockControlEventType)
        set(event, hidTypeField, dockSwipeHIDType)
        set(event, phaseField, phase)
        set(event, swipeMotionField, horizontalMotion)
        set(event, flagBitsField, directionFlag(toRight: toRight))
        setDouble(event, scrollYField, 0)
        setDouble(event, zoomDeltaXField, Double(Float.leastNonzeroMagnitude))  // required by the Dock
        if phase == 4 {
            setDouble(event, velocityXField, (toRight ? 1 : -1) * endVelocity)
            setDouble(event, velocityYField, 0)
        }
        return event
    }

    private static func set(_ event: CGEvent, _ field: UInt32, _ value: Int64) {
        event.setIntegerValueField(unsafeBitCast(field, to: CGEventField.self), value: value)
    }

    private static func setDouble(_ event: CGEvent, _ field: UInt32, _ value: Double) {
        event.setDoubleValueField(unsafeBitCast(field, to: CGEventField.self), value: value)
    }
}

/// Where the current desktop sits among the main display's desktops, from the window server's
/// private Spaces API (resolved at runtime, so a missing symbol just means "unknown").
public enum SpaceInfo {
    public struct Position: Equatable, Sendable {
        public let index: Int
        public let count: Int
    }

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias ActiveSpace = @convention(c) (Int32) -> UInt64
    private typealias ManagedSpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let handle = dlopen(nil, RTLD_LAZY), let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    /// The position of the active desktop on the display that has it, or `nil` if unknown.
    public static func current() -> Position? {
        guard let main = symbol("CGSMainConnectionID", as: MainConnection.self),
            let active = symbol("CGSGetActiveSpace", as: ActiveSpace.self),
            let managed = symbol("CGSCopyManagedDisplaySpaces", as: ManagedSpaces.self)
        else { return nil }
        let connection = main()
        let activeID = active(connection)
        guard let displays = managed(connection)?.takeRetainedValue() as? [[String: Any]] else { return nil }
        for display in displays {
            guard let spaces = display["Spaces"] as? [[String: Any]] else { continue }
            let ids = spaces.compactMap { ($0["ManagedSpaceID"] as? NSNumber)?.uint64Value }
            if let index = ids.firstIndex(of: activeID) { return Position(index: index, count: ids.count) }
        }
        return nil
    }
}
