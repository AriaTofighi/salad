// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox
import SaladKit

/// Chord hotkeys (PLAN.md §4.2, input path 1). Registered with `RegisterEventHotKey`, which
/// keeps working while Secure Input is on, unlike an event tap.
@MainActor
public final class HotKeyCenter {
    public static let shared = HotKeyCenter()

    /// A shortcut as Carbon understands it.
    public struct Shortcut: Sendable, Equatable {
        public let keyCode: UInt32
        public let carbonModifiers: UInt32

        public init(keyCode: UInt32, carbonModifiers: UInt32) {
            self.keyCode = keyCode
            self.carbonModifiers = carbonModifiers
        }

        /// ⇧⌘Space, the Phase 1 label-mode shortcut (PLAN.md §4.14).
        public static let shiftCommandSpace = Shortcut(
            keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(cmdKey | shiftKey))
    }

    private var handlers: [UInt32: @MainActor () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var installed = false
    private var nextID: UInt32 = 1

    private init() {}

    /// - Returns: An id for `unregister`, or `nil` if macOS refused (e.g. already taken).
    @discardableResult
    public func register(_ shortcut: Shortcut, handler: @escaping @MainActor () -> Void) -> UInt32? {
        installHandlerIfNeeded()
        let id = nextID
        nextID += 1

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x534C_4144), id: id)  // 'SLAD'
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.carbonModifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            Log.input.error("RegisterEventHotKey failed: \(status, privacy: .public)")
            return nil
        }
        refs[id] = ref
        handlers[id] = handler
        return id
    }

    public func unregister(_ id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers[id] = nil
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyEventHandler, 1, &spec, nil, nil)
    }
}

/// Carbon delivers hot key events on the main thread's event loop.
private func hotKeyEventHandler(
    _ next: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
    guard status == noErr else { return status }
    let id = hotKeyID.id
    MainActor.assumeIsolated { HotKeyCenter.shared.fire(id) }
    return noErr
}
