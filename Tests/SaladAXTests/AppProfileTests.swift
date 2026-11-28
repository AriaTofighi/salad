// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SaladKit
import Testing

@testable import SaladAX

@Suite("AppProfiles")
struct AppProfileTests {
    let profiles = AppProfiles(quirks: [
        "com.example.exact": AppQuirk(detection: .exhaustive),
        "com.example.web.*": AppQuirk(manualAccessibility: true),
        "com.example.web.special.*": AppQuirk(preferMouseClicks: true),
    ])

    @Test("exact bundle ids match")
    func exact() {
        #expect(profiles.quirk(for: "com.example.exact").detection == .exhaustive)
        #expect(profiles.quirk(for: "com.example.exactly") == AppQuirk())
    }

    @Test("prefix keys match, and the longest prefix wins")
    func prefixes() {
        #expect(profiles.quirk(for: "com.example.web.mail").manualAccessibility == true)
        #expect(profiles.quirk(for: "com.example.web.special.one").preferMouseClicks == true)
        #expect(profiles.quirk(for: "com.example.web.special.one").manualAccessibility == nil)
    }

    @Test("defaults come from the engine")
    func engineDefaults() {
        let native = AppProfile(bundleID: nil, engine: .native, quirk: AppQuirk())
        let electron = AppProfile(bundleID: nil, engine: .electron, quirk: AppQuirk())
        let optedOut = AppProfile(bundleID: nil, engine: .chromium, quirk: AppQuirk(manualAccessibility: false))
        #expect(!native.setsManualAccessibility)
        #expect(electron.setsManualAccessibility)
        #expect(!electron.setsEnhancedUserInterface)
        #expect(!optedOut.setsManualAccessibility)
        #expect(native.detection == .fast)
    }

    @Test("the bundled quirks.json decodes")
    func bundledFile() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/quirks.json")
        let file = try JSONDecoder().decode(QuirksFile.self, from: Data(contentsOf: url))
        #expect(file.version == 1)
        #expect(!file.apps.isEmpty)
    }

    @Test(
        "engines are detected from the frameworks an app ships",
        arguments: [
            ("Electron Framework.framework", nil as String?, AppEngine.electron),
            ("Chromium Embedded Framework.framework", nil, .cef),
            ("Example Browser Framework.framework", "Versions/Current/Libraries/libEGL.dylib", .chromium),
            ("Sparkle.framework", nil, .native),
        ])
    func engines(framework: String, file: String?, expected: AppEngine) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "salad-engine-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: root) }
        let frameworkURL = root.appendingPathComponent("Contents/Frameworks").appendingPathComponent(framework)
        try FileManager.default.createDirectory(at: frameworkURL, withIntermediateDirectories: true)
        if let file {
            let fileURL = frameworkURL.appendingPathComponent(file)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: fileURL.path, contents: Data())
        }
        #expect(AppProfiles.detectEngine(bundleURL: root) == expected)
    }

    @Test("an app with no Frameworks folder is native")
    func noFrameworks() {
        #expect(AppProfiles.detectEngine(bundleURL: URL(fileURLWithPath: "/nonexistent/App.app")) == .native)
    }
}
