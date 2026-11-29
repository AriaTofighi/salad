// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import SaladKit

@MainActor
@Suite("StableLabelStore")
struct StableLabelStoreTests {
    let app = "com.example.app"
    let alphabet = Array("fjdksl")

    func store() -> (StableLabelStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("salad-stable-\(UUID().uuidString)")
        return (StableLabelStore(directory: dir), dir)
    }

    @Test("two-letter labels are remembered; one-letter labels are not")
    func lengths() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(store.record("fj", signature: "a", bundleID: app, name: "Save", role: "AXButton"))
        #expect(!store.record("d", signature: "b", bundleID: app, name: "Open", role: "AXButton"))
        #expect(store.labels(for: app).keys.sorted() == ["a"])
    }

    @Test("a label that clashes with another remembered one is not remembered")
    func clashes() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.record("fj", signature: "a", bundleID: app, name: nil, role: "AXButton")
        #expect(!store.record("fjd", signature: "b", bundleID: app, name: nil, role: "AXButton"))
        #expect(!store.record("fj", signature: "c", bundleID: app, name: nil, role: "AXButton"))
        #expect(store.record("fj", signature: "c", bundleID: "com.other", name: nil, role: "AXButton"))
    }

    @Test("clicking a remembered element again keeps its label and refreshes it")
    func reuse() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let then = Date(timeIntervalSince1970: 1_000)
        store.record("fj", signature: "a", bundleID: app, name: nil, role: "AXButton", now: then)
        store.record("kk", signature: "a", bundleID: app, name: nil, role: "AXButton", now: then.addingTimeInterval(60))
        #expect(store.labels(for: app)["a"]?.label == "fj")
        #expect(store.labels(for: app)["a"]?.lastUsed == then.addingTimeInterval(60))
    }

    @Test("labels unused for the maximum age are forgotten, custom ones kept")
    func prune() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = Date(timeIntervalSince1970: 0)
        store.record("fj", signature: "a", bundleID: app, name: nil, role: "AXButton", now: old)
        store.record("dk", signature: "b", bundleID: app, name: nil, role: "AXButton", now: old)
        #expect(store.setLabel("ss", signature: "b", bundleID: app, alphabet: alphabet) == nil)
        store.prune(now: old.addingTimeInterval(store.maxAge + 1))
        #expect(store.labels(for: app).keys.sorted() == ["b"])
    }

    @Test("labels set in Settings are validated")
    func setLabel() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.record("fj", signature: "a", bundleID: app, name: "Save", role: "AXButton")
        store.record("dk", signature: "b", bundleID: app, name: "Open", role: "AXButton")
        #expect(store.setLabel("", signature: "a", bundleID: app, alphabet: alphabet) != nil)
        #expect(store.setLabel("xq", signature: "a", bundleID: app, alphabet: alphabet) != nil)
        #expect(store.setLabel("d", signature: "a", bundleID: app, alphabet: alphabet) != nil)  // starts "dk"
        // One letter is fine when chosen by hand.
        #expect(store.setLabel("S", signature: "a", bundleID: app, alphabet: alphabet) == nil)
        #expect(store.labels(for: app)["a"]?.label == "s")
        #expect(store.labels(for: app)["a"]?.isCustom == true)
    }

    @Test("labels survive a reload")
    func persistence() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.record("fj", signature: "a", bundleID: app, name: "Save", role: "AXButton")
        store.saveNow()
        let reloaded = StableLabelStore(directory: dir)
        #expect(reloaded.labels(for: app)["a"]?.label == "fj")
    }
}
