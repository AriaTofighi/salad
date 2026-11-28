// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import SaladKit

@MainActor
@Suite("Settings")
struct SettingsTests {
    func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("salad-settings-\(UUID().uuidString)")
    }

    @Test("a fresh store writes the defaults")
    func writesDefaults() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir, watch: false)
        #expect(store.settings == AppSettings())
        let onDisk = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: store.fileURL))
        #expect(onDisk == AppSettings())
    }

    @Test("missing keys fall back to defaults")
    func partialFile() throws {
        let json = #"{"scrolling": {"speed": 500}, "sounds": {}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.scrolling.speed == 500)
        #expect(settings.scrolling.dashSpeed == AppSettings().scrolling.dashSpeed)
        #expect(settings.shortcuts.labels == .shiftCommandSpace)
        #expect(settings.sounds == AppSettings.Sounds())
    }

    @Test("an explicit null unbinds a shortcut and survives a round trip")
    func nullUnbinds() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"shortcuts": {"labels": null}}"#.utf8))
        #expect(settings.shortcuts.labels == nil)
        let again = try JSONDecoder().decode(AppSettings.self, from: SettingsStore.encoder.encode(settings))
        #expect(again.shortcuts.labels == nil)
    }

    @Test("a wrongly typed value is ignored, not fatal")
    func wrongType() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"scrolling": {"speed": "fast"}}"#.utf8))
        #expect(settings.scrolling.speed == AppSettings().scrolling.speed)
    }

    @Test("shortcuts and modifiers round-trip readably")
    func shortcutCoding() throws {
        var settings = AppSettings()
        settings.shortcuts.search = .chord(keyCode: 1, modifiers: .hyper)
        settings.shortcuts.scroll = .modifierTap(key: .rightCommand, double: true)
        let data = try SettingsStore.encoder.encode(settings)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""command""#))
        #expect(text.contains(#""rightCommand""#))
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
    }

    @Test("invalid JSON on disk keeps the last good settings and reports why")
    func invalidFile() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir, watch: false)
        store.update { $0.scrolling.speed = 777 }
        store.saveNow()
        try Data("{ not json".utf8).write(to: store.fileURL)
        store.loadFromDisk()
        #expect(store.settings.scrolling.speed == 777)
        #expect(store.lastError != nil)
    }

    @Test("edits made to the file are picked up; our own writes are ignored")
    func externalEdit() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir, watch: false)
        var changes = 0
        store.observe { _ in changes += 1 }  // called once immediately
        store.update { $0.sounds.clicks = true }
        store.saveNow()
        store.loadFromDisk()  // our own write: no extra change
        #expect(changes == 2)

        var edited = store.settings
        edited.scrolling.dashSpeed = 200
        try SettingsStore.encoder.encode(edited).write(to: store.fileURL)
        store.loadFromDisk()
        #expect(store.settings.scrolling.dashSpeed == 200)
        #expect(changes == 3)
        #expect(store.lastError == nil)
    }

    @Test("restoring the file to Salad's own last write still applies")
    func restoreToOwnWrite() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir, watch: false)
        let original = try Data(contentsOf: store.fileURL)  // Salad's own write

        var edited = store.settings
        edited.appearance.theme = .dark
        try SettingsStore.encoder.encode(edited).write(to: store.fileURL)
        store.loadFromDisk()
        #expect(store.settings.appearance.theme == .dark)

        try original.write(to: store.fileURL)  // e.g. `git checkout` of the dotfile
        store.loadFromDisk()
        #expect(store.settings.appearance.theme == .classic)
    }

    @Test("export and import round-trip")
    func exportImport() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir, watch: false)
        store.update { $0.appearance.theme = .dark }
        let data = try store.exportData()
        store.resetToDefaults()
        #expect(store.settings.appearance.theme == .classic)
        try store.importData(data)
        #expect(store.settings.appearance.theme == .dark)
    }

    @Test("label alphabets drop reserved and repeated characters")
    func alphabet() {
        var labels = AppSettings.Labels()
        labels.alphabet = "FfJ/;j k*"
        #expect(labels.cleanedAlphabet == ["f", "j", "k"])
        #expect(labels.alphabetProblem == nil)
        labels.alphabet = "a/;"
        #expect(labels.alphabetProblem != nil)
    }

    @Test("modifier sets convert to Carbon bits and symbols")
    func modifiers() {
        let set: ModifierSet = [.shift, .command]
        #expect(set.carbon == (1 << 8 | 1 << 9))
        #expect(set.symbols == "⇧⌘")
        #expect(ModifierSet(cgFlags: set.cgFlags) == set)
        #expect(ModifierSet.hyper.symbols == "Hyper ")
    }
}

@Suite("ShortcutConflicts")
struct ShortcutConflictTests {
    @Test("well-known shortcuts are flagged")
    func wellKnown() {
        #expect(ShortcutConflicts.conflict(for: .chord(keyCode: 49, modifiers: [.command])) != nil)
        #expect(ShortcutConflicts.conflict(for: .chord(keyCode: 44, modifiers: [.shift, .command])) != nil)
    }

    @Test("modifier taps and Hyper chords never conflict")
    func neverConflicting() {
        #expect(ShortcutConflicts.conflict(for: .modifierTap(key: .rightCommand, double: false)) == nil)
        #expect(ShortcutConflicts.conflict(for: .chord(keyCode: 3, modifiers: .hyper)) == nil)
    }

    @Test("event-flag modifiers decode")
    func eventFlags() {
        #expect(ShortcutConflicts.modifiers(fromEventFlags: (1 << 17) | (1 << 20)) == [.shift, .command])
    }
}
