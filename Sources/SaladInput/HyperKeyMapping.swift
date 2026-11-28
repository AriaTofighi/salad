// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import IOKit
import IOKit.hidsystem
import SaladKit

/// Remaps Caps Lock to F18 for the Hyper key (PLAN.md §4.2, "HyperKey").
///
/// Uses `hidutil`'s user key mapping: no root, no driver, and it resets at logout. Other
/// mappings the user has are kept (read, merge, write). The key tap then turns F18 into
/// ⌃⌥⇧⌘. Before remapping, Caps Lock is switched off, or a user who had it on would be
/// stuck typing capitals with no key left to turn it off.
public enum HyperKeyMapping {
    public struct Mapping: Equatable, Sendable {
        public let source: UInt64
        public let destination: UInt64
    }

    static let capsLock: UInt64 = 0x7_0000_0039
    static let f18: UInt64 = 0x7_0000_006D
    static let ours = Mapping(source: capsLock, destination: f18)

    public static var isActive: Bool {
        currentMappings().contains(ours)
    }

    public static func enable() {
        clearCapsLock()
        var mappings = currentMappings()
        guard !mappings.contains(ours) else { return }
        mappings.removeAll { $0.source == capsLock }  // ours replaces any other Caps Lock mapping
        mappings.append(ours)
        apply(mappings)
        Log.input.info("Hyper key on: Caps Lock → F18")
    }

    public static func disable() {
        var mappings = currentMappings()
        guard mappings.contains(ours) else { return }
        mappings.removeAll { $0 == ours }
        apply(mappings)
        Log.input.info("Hyper key off: Caps Lock restored")
    }

    // MARK: hidutil

    static func currentMappings() -> [Mapping] {
        parse(run(["property", "--get", "UserKeyMapping"]) ?? "")
    }

    /// Parses `hidutil property --get UserKeyMapping`, which prints `(null)` or a list of
    /// `{ HIDKeyboardModifierMappingDst = …; HIDKeyboardModifierMappingSrc = …; }` blocks.
    static func parse(_ output: String) -> [Mapping] {
        output.components(separatedBy: "{").dropFirst().compactMap { block in
            func number(_ key: String) -> UInt64? {
                guard let range = block.range(of: "\(key) = ") else { return nil }
                let digits = block[range.upperBound...].prefix { $0.isNumber }
                return UInt64(digits)
            }
            guard let source = number("HIDKeyboardModifierMappingSrc"),
                let destination = number("HIDKeyboardModifierMappingDst")
            else { return nil }
            return Mapping(source: source, destination: destination)
        }
    }

    static func json(for mappings: [Mapping]) -> String {
        let entries = mappings.map {
            "{\"HIDKeyboardModifierMappingSrc\":\($0.source),\"HIDKeyboardModifierMappingDst\":\($0.destination)}"
        }
        return "{\"UserKeyMapping\":[\(entries.joined(separator: ","))]}"
    }

    private static func apply(_ mappings: [Mapping]) {
        _ = run(["property", "--set", json(for: mappings)])
    }

    private static func run(_ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            Log.input.error("hidutil failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    /// Turns the Caps Lock state (and its light) off.
    private static func clearCapsLock() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            return
        }
        defer { IOServiceClose(connect) }
        IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), false)
    }
}
