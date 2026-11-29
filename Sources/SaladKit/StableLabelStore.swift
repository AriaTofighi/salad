// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Observation

/// One remembered label (PLAN.md F14).
public struct StableLabel: Codable, Equatable, Sendable {
    public var label: String
    /// The element's name when it was clicked, for the editor in Settings.
    public var name: String?
    public var role: String
    public var lastUsed: Date
    /// Set when the user chose this label in Settings: it's never replaced automatically.
    public var isCustom: Bool

    public init(label: String, name: String?, role: String, lastUsed: Date, isCustom: Bool = false) {
        self.label = label
        self.name = name
        self.role = role
        self.lastUsed = lastUsed
        self.isCustom = isCustom
    }
}

/// Remembers the labels of clicked elements so they keep them (PLAN.md §4.4, "Stable labels").
///
/// Stored per app (bundle id) and element signature in
/// `~/Library/Application Support/Salad/stable-labels.json`. Machine-local on purpose: element
/// signatures are only meaningful for the app versions on this Mac.
///
/// Rules that keep labels short for everyone else:
/// - Only labels of two or more letters are remembered automatically. A remembered one-letter
///   label would take that letter away as a start for every other label in the app.
/// - A label that clashes with another remembered label of the same app (equal, or one starts
///   the other) isn't remembered.
/// - Labels not used for `maxAge` are forgotten.
@MainActor
@Observable
public final class StableLabelStore {
    /// Bundle id → element signature → label.
    public private(set) var apps: [String: [String: StableLabel]] = [:]

    public let fileURL: URL
    @ObservationIgnored public var maxAge: TimeInterval = 30 * 24 * 60 * 60
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Salad", isDirectory: true)
    }

    private struct File: Codable {
        var version = 1
        var apps: [String: [String: StableLabel]]
    }

    public init(directory: URL = StableLabelStore.defaultDirectory, now: Date = .now) {
        fileURL = directory.appendingPathComponent("stable-labels.json")
        if let data = try? Data(contentsOf: fileURL), let file = try? Self.decoder.decode(File.self, from: data) {
            apps = file.apps
        }
        if prune(now: now) { scheduleSave() }
    }

    public func labels(for bundleID: String) -> [String: StableLabel] {
        apps[bundleID] ?? [:]
    }

    /// Remembers that the element with `signature` was clicked with `label`.
    /// - Returns: Whether the label is now remembered.
    @discardableResult
    public func record(
        _ label: String, signature: String, bundleID: String, name: String?, role: String, now: Date = .now
    ) -> Bool {
        guard !signature.isEmpty else { return false }
        if var existing = apps[bundleID]?[signature] {
            existing.lastUsed = now
            apps[bundleID]?[signature] = existing
            scheduleSave()
            return true
        }
        guard label.count >= 2, !clashes(label, in: bundleID, except: signature) else { return false }
        apps[bundleID, default: [:]][signature] = StableLabel(label: label, name: name, role: role, lastUsed: now)
        scheduleSave()
        return true
    }

    /// Sets a label chosen in Settings.
    /// - Parameter alphabet: The letters labels may use.
    /// - Returns: Why the label can't be used, or `nil` on success.
    public func setLabel(_ label: String, signature: String, bundleID: String, alphabet: [Character]) -> String? {
        let label = label.lowercased().trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return "A label needs at least one letter." }
        guard label.allSatisfy({ alphabet.contains($0) }) else { return "Use only the label letters set above." }
        if let other = clash(label, in: bundleID, except: signature) {
            return
                "Conflicts with \"\(other.label.uppercased())\"\(other.name.map { " (\($0))" } ?? "") — one label can't be the start of another."
        }
        guard var entry = apps[bundleID]?[signature] else { return "That label no longer exists." }
        entry.label = label
        entry.isCustom = true
        apps[bundleID]?[signature] = entry
        scheduleSave()
        return nil
    }

    public func remove(signature: String, bundleID: String) {
        apps[bundleID]?[signature] = nil
        if apps[bundleID]?.isEmpty == true { apps[bundleID] = nil }
        scheduleSave()
    }

    /// Forgets every remembered label of one app, or of all apps.
    public func removeAll(bundleID: String? = nil) {
        if let bundleID { apps[bundleID] = nil } else { apps.removeAll() }
        scheduleSave()
    }

    /// Forgets labels not used for `maxAge` (custom labels are kept).
    @discardableResult
    public func prune(now: Date = .now) -> Bool {
        var changed = false
        for (bundleID, entries) in apps {
            let kept = entries.filter { $0.value.isCustom || now.timeIntervalSince($0.value.lastUsed) < maxAge }
            if kept.count != entries.count {
                changed = true
                apps[bundleID] = kept.isEmpty ? nil : kept
            }
        }
        return changed
    }

    public func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        write()
    }

    // MARK: Private

    private func clashes(_ label: String, in bundleID: String, except signature: String) -> Bool {
        clash(label, in: bundleID, except: signature) != nil
    }

    private func clash(_ label: String, in bundleID: String, except signature: String) -> StableLabel? {
        apps[bundleID]?.first { key, entry in
            key != signature && (entry.label.hasPrefix(label) || label.hasPrefix(entry.label))
        }?.value
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.write()
        }
    }

    private func write() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.encoder.encode(File(apps: apps)).write(to: fileURL, options: .atomic)
        } catch {
            Log.app.error("Saving stable labels failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
