// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import SaladKit

@MainActor
@Suite("StatsStore")
struct StatsStoreTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    func store() -> (StatsStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("salad-stats-\(UUID().uuidString)")
        return (StatsStore(directory: dir, calendar: calendar), dir)
    }

    @Test("nothing is recorded while stats are off")
    func off() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.record(.labels)
        store.recordClick(bundleID: "com.example")
        #expect(store.days.isEmpty)
    }

    @Test("modes and clicks are counted per day and per app")
    func counting() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.isEnabled = true
        let day1 = Date(timeIntervalSince1970: 86_400 * 100 + 3_600)
        let day2 = day1.addingTimeInterval(86_400)
        store.record(.labels, now: day1)
        store.record(.search, now: day1)
        store.recordClick(bundleID: "com.a", now: day1)
        store.recordClick(bundleID: "com.a", now: day2)
        store.recordClick(bundleID: "com.b", now: day2)

        let days = store.lastDays(3, now: day2)
        #expect(days.count == 3)
        #expect(days.map(\.day.clicks) == [0, 1, 2])
        let total = store.total(lastDays: 3, now: day2)
        #expect(total.clicks == 3)
        #expect(total.labels == 1)
        #expect(total.apps == ["com.a": 2, "com.b": 1])
    }

    @Test("reset clears everything and stats survive a reload")
    func persistence() {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.isEnabled = true
        store.recordClick(bundleID: "com.a")
        store.saveNow()
        #expect(StatsStore(directory: dir, calendar: calendar).days.count == 1)
        store.reset()
        #expect(StatsStore(directory: dir, calendar: calendar).days.isEmpty)
    }

    @Test("days older than the retention window are pruned by calendar age")
    func retentionByCalendarAge() throws {
        let (store, dir) = store()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.isEnabled = true

        let today = Date(timeIntervalSince1970: 1_764_300_000)  // 2025-11-28 UTC
        let withinWindow = try #require(calendar.date(byAdding: .day, value: -(StatsStore.keepDays - 1), to: today))
        let justExpired = try #require(calendar.date(byAdding: .day, value: -StatsStore.keepDays, to: today))
        let yearsAgo = try #require(calendar.date(byAdding: .year, value: -6, to: today))

        store.recordClick(bundleID: "com.old", now: yearsAgo)
        store.recordClick(bundleID: "com.expired", now: justExpired)
        store.recordClick(bundleID: "com.edge", now: withinWindow)
        store.recordClick(bundleID: "com.current", now: today)
        store.saveNow(now: today)

        let reloaded = StatsStore(directory: dir, calendar: calendar, now: today)
        #expect(Set(reloaded.days.keys) == [store.key(for: withinWindow), store.key(for: today)])

        // Advancing the clock past the window also prunes stale days on load.
        let later = try #require(calendar.date(byAdding: .year, value: 2, to: today))
        let prunedOnLoad = StatsStore(directory: dir, calendar: calendar, now: later)
        #expect(prunedOnLoad.days.isEmpty)
    }
}
