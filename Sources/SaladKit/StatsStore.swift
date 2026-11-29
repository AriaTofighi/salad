// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Observation

/// Opt-in usage counts, kept only on this Mac (PLAN.md F22, §4.16).
///
/// Counts per day: how often each mode started, how many clicks Salad made, and in which apps.
/// Nothing is recorded unless `isEnabled`; nothing ever leaves the Mac. Stored in
/// `~/Library/Application Support/Salad/stats.json`, a year at most.
@MainActor
@Observable
public final class StatsStore {
    public struct Day: Codable, Equatable, Sendable {
        public var labels = 0
        public var search = 0
        public var scroll = 0
        public var clicks = 0
        /// Clicks per app (bundle id).
        public var apps: [String: Int] = [:]
        public init() {}
    }

    public enum Mode: Sendable {
        case labels, search, scroll
    }

    /// Day key ("yyyy-MM-dd", local time) → counts.
    public private(set) var days: [String: Day] = [:]
    /// Set from settings; while off, `record…` does nothing.
    @ObservationIgnored public var isEnabled = false
    public let fileURL: URL
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private let calendar: Calendar

    static let keepDays = 365

    public init(directory: URL = StableLabelStore.defaultDirectory, calendar: Calendar = .current, now: Date = .now) {
        fileURL = directory.appendingPathComponent("stats.json")
        self.calendar = calendar
        if let data = try? Data(contentsOf: fileURL),
            let loaded = try? JSONDecoder().decode([String: Day].self, from: data)
        {
            days = loaded
            if prune(now: now) { scheduleSave(now: now) }
        }
    }

    public func record(_ mode: Mode, now: Date = .now) {
        guard isEnabled else { return }
        update(now) { day in
            switch mode {
            case .labels: day.labels += 1
            case .search: day.search += 1
            case .scroll: day.scroll += 1
            }
        }
    }

    public func recordClick(bundleID: String?, now: Date = .now) {
        guard isEnabled else { return }
        update(now) { day in
            day.clicks += 1
            if let bundleID { day.apps[bundleID, default: 0] += 1 }
        }
    }

    /// The last `count` days, oldest first, including days with nothing recorded.
    public func lastDays(_ count: Int, now: Date = .now) -> [(date: Date, day: Day)] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return (date, days[key(for: date)] ?? Day())
        }
    }

    /// All counts of the last `count` days added together.
    public func total(lastDays count: Int, now: Date = .now) -> Day {
        lastDays(count, now: now).reduce(into: Day()) { total, entry in
            total.labels += entry.day.labels
            total.search += entry.day.search
            total.scroll += entry.day.scroll
            total.clicks += entry.day.clicks
            for (app, clicks) in entry.day.apps { total.apps[app, default: 0] += clicks }
        }
    }

    public func reset() {
        days.removeAll()
        saveNow()
    }

    public func saveNow(now: Date = .now) {
        pendingSave?.cancel()
        pendingSave = nil
        write(now: now)
    }

    /// Drops days older than `keepDays` calendar days.
    @discardableResult
    public func prune(now: Date = .now) -> Bool {
        let today = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: -(Self.keepDays - 1), to: today) else { return false }
        let cutoffKey = key(for: cutoff)
        let before = days.count
        days = days.filter { $0.key >= cutoffKey }
        return days.count != before
    }

    // MARK: Private

    private func update(_ now: Date, _ change: (inout Day) -> Void) {
        change(&days[key(for: now), default: Day()])
        scheduleSave(now: now)
    }

    func key(for date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func scheduleSave(now: Date = .now) {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.pendingSave = nil
            self?.write(now: now)
        }
    }

    private func write(now: Date = .now) {
        // Keep a year at most.
        prune(now: now)
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(days).write(to: fileURL, options: .atomic)
        } catch {
            Log.app.error("Saving stats failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
