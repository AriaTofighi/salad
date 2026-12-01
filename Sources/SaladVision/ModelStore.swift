// SPDX-License-Identifier: GPL-3.0-or-later

import CoreML
import CryptoKit
import Foundation
import Observation
import SaladKit

/// Where the UI detector comes from (PLAN.md §4.11, "Download on demand").
public struct ModelManifest: Codable, Equatable, Sendable {
    /// A zip holding one `.mlpackage`.
    public let url: URL
    /// SHA-256 of the zip, lowercase hex. The download is refused if it doesn't match.
    public let sha256: String
    public let version: String
    /// The weights' license, shown before downloading (the default model is AGPL-3.0).
    public let license: String

    public init(url: URL, sha256: String, version: String, license: String) {
        self.url = url
        self.sha256 = sha256
        self.version = version
        self.license = license
    }

    /// The published model: OmniParser v2.0 `icon_detect` at Hugging Face revision f55d0750e5b9,
    /// converted by the `vision/` pipeline (release `vision-model-f55d0750e5b9`).
    public static let published: ModelManifest? = URL(
        string: "https://github.com/AriaTofighi/salad/releases/download/vision-model-f55d0750e5b9/UIDetector.zip"
    ).map { url in
        ModelManifest(
            url: url, sha256: "6a647d85fec35e98e6c12c85a6e2e44cfe18fbb455986412ecbb6b6416a5d9f8",
            version: "OmniParser 2.0", license: "AGPL-3.0")
    }
}

/// Downloads, verifies, compiles and keeps the UI detector (PLAN.md §4.11).
///
/// The model is a separate, opt-in download with its own license, stored in
/// `~/Library/Application Support/Salad/Models`. Only a compiled Core ML model is ever loaded:
/// the original training weights (Python pickles, which can run code when loaded) never come
/// near Salad.
@MainActor
@Observable
public final class ModelStore {
    public enum State: Equatable, Sendable {
        case notInstalled
        case downloading
        case installed(version: String)
        case failed(String)
    }

    public private(set) var state = State.notInstalled
    public let directory: URL

    public var compiledModelURL: URL { directory.appendingPathComponent("UIDetector.mlmodelc") }
    private var versionURL: URL { directory.appendingPathComponent("UIDetector.version") }

    public init(directory: URL = StableLabelStore.defaultDirectory.appendingPathComponent("Models")) {
        self.directory = directory
        if FileManager.default.fileExists(atPath: compiledModelURL.path) {
            let version = (try? String(contentsOf: versionURL, encoding: .utf8)) ?? "unknown"
            state = .installed(version: version.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    public var isInstalled: Bool {
        if case .installed = state { return true }
        return false
    }

    public func install(_ manifest: ModelManifest) async {
        state = .downloading
        do {
            let (zip, _) = try await URLSession.shared.download(from: manifest.url)
            defer { try? FileManager.default.removeItem(at: zip) }
            guard try Self.sha256(of: zip) == manifest.sha256.lowercased() else {
                throw ModelError("The download didn't match its checksum, so it wasn't installed.")
            }
            let unpacked = FileManager.default.temporaryDirectory.appendingPathComponent(
                "salad-model-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: unpacked) }
            try Self.unzip(zip, to: unpacked)
            guard let package = try Self.findPackage(in: unpacked) else {
                throw ModelError("The download didn't contain a Core ML model.")
            }
            let compiled = try await MLModel.compileModel(at: package)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: compiledModelURL.path) {
                try FileManager.default.removeItem(at: compiledModelURL)
            }
            try FileManager.default.moveItem(at: compiled, to: compiledModelURL)
            try manifest.version.write(to: versionURL, atomically: true, encoding: .utf8)
            _ = try UIDetector(compiledModelURL: compiledModelURL)  // fails now rather than at first use
            state = .installed(version: manifest.version)
        } catch {
            state = .failed((error as? ModelError)?.message ?? error.localizedDescription)
        }
    }

    public func remove() {
        try? FileManager.default.removeItem(at: compiledModelURL)
        try? FileManager.default.removeItem(at: versionURL)
        state = .notInstalled
    }

    // MARK: Helpers

    struct ModelError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    /// Streams the file through SHA-256, so a large download isn't held in memory.
    nonisolated static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func unzip(_ zip: URL, to destination: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, destination.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ModelError("The download couldn't be unpacked.") }
    }

    private static func findPackage(in directory: URL) throws -> URL? {
        let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            if url.pathExtension == "mlpackage" || url.pathExtension == "mlmodel" { return url }
        }
        return nil
    }
}
