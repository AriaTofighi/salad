// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import CoreGraphics

/// A thin, `Sendable` wrapper around `AXUIElement` (PLAN.md §4.3).
///
/// The AX API is safe to call from any thread. Every call is a blocking IPC round trip to the
/// target app, so callers run them on an `AXWorkerPool` queue, never on the Swift concurrency
/// thread pool or the main thread.
public struct AXElement: @unchecked Sendable, Hashable {
    public let ref: AXUIElement

    public init(_ ref: AXUIElement) {
        self.ref = ref
    }

    public static func application(pid: pid_t) -> AXElement {
        AXElement(AXUIElementCreateApplication(pid))
    }

    public static func == (lhs: AXElement, rhs: AXElement) -> Bool {
        CFEqual(lhs.ref, rhs.ref)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(ref))
    }

    public func setMessagingTimeout(_ seconds: Float) {
        AXUIElementSetMessagingTimeout(ref, seconds)
    }

    // MARK: Reading

    public func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ref, name as CFString, &value) == .success else { return nil }
        return value
    }

    public func element(_ name: String) -> AXElement? {
        AXDecode.element(attribute(name))
    }

    public func elements(_ name: String) -> [AXElement] {
        AXDecode.elements(attribute(name))
    }

    public func string(_ name: String) -> String? {
        attribute(name) as? String
    }

    public func bool(_ name: String) -> Bool? {
        attribute(name) as? Bool
    }

    /// Fetches several attributes in one IPC round trip. Missing attributes come back `nil`.
    public func values(_ names: [String]) -> [CFTypeRef?] {
        var result: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(
            ref, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &result)
        guard status == .success, let array = result as? [AnyObject], array.count == names.count else {
            return Array(repeating: nil, count: names.count)
        }
        return array.map { item in
            let value = item as CFTypeRef
            if CFGetTypeID(value) == AXValueGetTypeID(),
                AXValueGetType(unsafeDowncast(value, to: AXValue.self)) == .axError
            {
                return nil
            }
            return value
        }
    }

    public func actionNames() -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(ref, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    // MARK: Writing

    @discardableResult
    public func perform(_ action: String) -> AXError {
        AXUIElementPerformAction(ref, action as CFString)
    }

    @discardableResult
    public func set(_ name: String, to value: CFTypeRef) -> AXError {
        AXUIElementSetAttributeValue(ref, name as CFString, value)
    }
}

/// Decoding helpers for attribute values.
public enum AXDecode {
    public static func element(_ value: CFTypeRef?) -> AXElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return AXElement(unsafeDowncast(value, to: AXUIElement.self))
    }

    public static func elements(_ value: CFTypeRef?) -> [AXElement] {
        guard let array = value as? [AnyObject] else { return [] }
        return array.compactMap { element($0 as CFTypeRef) }
    }

    public static func point(_ value: CFTypeRef?) -> CGPoint? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var point = CGPoint.zero
        guard AXValueGetType(axValue) == .cgPoint, AXValueGetValue(axValue, .cgPoint, &point) else { return nil }
        return point
    }

    public static func size(_ value: CFTypeRef?) -> CGSize? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var size = CGSize.zero
        guard AXValueGetType(axValue) == .cgSize, AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return size
    }
}
