// SPDX-License-Identifier: GPL-3.0-or-later

import CryptoKit
import Foundation
import Observation

/// Loads, saves and watches `~/.config/salad/config.json` (PLAN.md §4.14, X6).
///
/// The file is the single source of truth: no copy lives in `UserDefaults`, so the two can
/// never disagree. Edits in Settings are saved (debounced) with atomic writes; edits made to the
/// file by hand are picked up live. Both the folder (for editors that write a temp file and rename
/// it over the old one) and the file itself (for editors and scripts that write in place) are
/// watched. Salad's own writes are recognised by their content hash and ignored.
@MainActor
@Observable
public final class SettingsStore {
    public private(set) var settings: AppSettings
    /// Why the file on disk couldn't be used, shown in Settings → Advanced. The last good
    /// settings stay in effect meanwhile.
    public private(set) var lastError: String?

    public let fileURL: URL
    public var directoryURL: URL { fileURL.deletingLastPathComponent() }

    @ObservationIgnored private var observers: [(AppSettings) -> Void] = []
    @ObservationIgnored private var lastKnownHash: Data?
    @ObservationIgnored private var hasUnsavedChanges = false
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var directoryWatch: DescriptorWatch?
    @ObservationIgnored private var fileWatch: DescriptorWatch?

    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/salad", isDirectory: true)
    }

    /// - Parameter watch: Pick up edits made to the file outside Salad.
    public init(directory: URL = SettingsStore.defaultDirectory, watch: Bool = true) {
        fileURL = directory.appendingPathComponent("config.json")
        settings = AppSettings()
        loadFromDisk(writeDefaultsIfMissing: true)
        if watch { startWatching() }
    }

    /// Calls `observer` now and after every change.
    public func observe(_ observer: @escaping (AppSettings) -> Void) {
        observers.append(observer)
        observer(settings)
    }

    /// Changes settings and saves them shortly after.
    public func update(_ change: (inout AppSettings) -> Void) {
        var updated = settings
        change(&updated)
        guard updated != settings else { return }
        apply(updated)
        hasUnsavedChanges = true
        scheduleSave()
    }

    public func resetToDefaults() {
        update { $0 = AppSettings() }
    }

    /// Writes any pending change immediately (call before quitting).
    public func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard hasUnsavedChanges else { return }
        write()
    }

    // MARK: Import and export

    public func exportData() throws -> Data {
        try Self.encoder.encode(settings)
    }

    public func importData(_ data: Data) throws {
        let imported = try JSONDecoder().decode(AppSettings.self, from: data)
        update { $0 = imported }
    }

    // MARK: Disk

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    /// Re-reads the file; called by the watcher and usable directly in tests.
    public func loadFromDisk(writeDefaultsIfMissing: Bool = false) {
        guard let data = try? Data(contentsOf: fileURL) else {
            if writeDefaultsIfMissing { write() }
            return
        }
        let hash = Self.hash(data)
        if hash == lastKnownHash { return }  // unchanged file or our own write coming back
        // Someone else changed the file. Record its hash so unrelated folder events don't
        // re-trigger a load, and drop any stale pending save so it won't overwrite the edit.
        lastKnownHash = hash
        pendingSave?.cancel()
        pendingSave = nil
        hasUnsavedChanges = false
        do {
            let loaded = try JSONDecoder().decode(AppSettings.self, from: data)
            lastError = nil
            if loaded != settings { apply(loaded) }
        } catch {
            lastError = Self.describe(error)
            Log.app.error("config.json not applied: \(self.lastError ?? "", privacy: .public)")
        }
    }

    private func apply(_ updated: AppSettings) {
        settings = updated
        for observer in observers { observer(updated) }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.pendingSave = nil
            guard self?.hasUnsavedChanges == true else { return }
            self?.write()
        }
    }

    private func write() {
        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            var data = try Self.encoder.encode(settings)
            data.append(0x0A)  // trailing newline, friendlier in dotfiles
            let hash = Self.hash(data)
            try data.write(to: fileURL, options: .atomic)
            lastKnownHash = hash
            hasUnsavedChanges = false
            lastError = nil
            if directoryWatch != nil { refreshFileWatch() }
        } catch {
            lastError = "Couldn't save settings: \(error.localizedDescription)"
            Log.app.error("Saving config.json failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func startWatching() {
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        directoryWatch = DescriptorWatch(path: directoryURL.path, events: .write) { [weak self] in
            self?.handleWatchEvent()
        }
        refreshFileWatch()
    }

    private func handleWatchEvent() {
        refreshFileWatch()
        loadFromDisk()
    }

    private func refreshFileWatch() {
        guard let identity = Self.fileIdentity(at: fileURL.path) else {
            fileWatch = nil
            return
        }
        if fileWatch?.identity == identity { return }
        fileWatch = DescriptorWatch(
            path: fileURL.path, events: [.write, .extend, .delete, .rename, .revoke]
        ) { [weak self] in
            self?.handleWatchEvent()
        }
    }

    private static func fileIdentity(at path: String) -> FileIdentity? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return FileIdentity(device: info.st_dev, inode: info.st_ino)
    }

    private static func hash(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    private static func describe(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return error.localizedDescription }
        switch decoding {
        case .dataCorrupted(let context):
            let detail = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            return "The file isn't valid JSON. \(detail ?? context.debugDescription)"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .keyNotFound(_, let context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return "Unexpected value at \(path.isEmpty ? "the top level" : path): \(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}

private struct FileIdentity: Equatable {
    let device: dev_t
    let inode: ino_t
}

/// Watches a single path with a kqueue dispatch source, cancelling it on replacement or deinit.
private final class DescriptorWatch {
    private let source: DispatchSourceFileSystemObject
    let identity: FileIdentity?

    init?(path: String, events: DispatchSource.FileSystemEvent, handler: @escaping @MainActor @Sendable () -> Void) {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        identity = fstat(descriptor, &info) == 0 ? FileIdentity(device: info.st_dev, inode: info.st_ino) : nil
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: events, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated(handler)
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    deinit {
        source.cancel()
    }
}
