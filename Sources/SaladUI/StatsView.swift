// SPDX-License-Identifier: GPL-3.0-or-later

import Charts
import SaladKit
import SwiftUI

/// The Stats pane (PLAN.md F22): headline numbers, clicks per day, and the apps used most.
/// Local only, and off until turned on.
struct StatsView: View {
    let stats: StatsStore
    let settings: SettingsStore
    let appName: (String) -> String

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedDay: Date?
    @State private var confirmingReset = false

    private let window = 30

    var body: some View {
        let days = stats.lastDays(window)
        let total = stats.total(lastDays: window)
        Section {
            Toggle("Keep usage stats", isOn: enabled)
        } footer: {
            Text("Counts how often you use Salad and in which apps. Stored only on this Mac, never sent anywhere.")
                .foregroundStyle(.secondary)
        }
        if settings.settings.stats.enabled {
            Section("Last \(window) days") {
                HStack(spacing: 12) {
                    StatTile(title: "Clicks", value: total.clicks.formatted())
                    StatTile(title: "Time saved", value: timeSaved(clicks: total.clicks))
                    StatTile(title: "Labels", value: total.labels.formatted())
                    StatTile(title: "Search", value: total.search.formatted())
                    StatTile(title: "Scroll", value: total.scroll.formatted())
                }
                clicksChart(days)
            }
            Section("Most clicked apps") {
                let top = total.apps.sorted { $0.value > $1.value }.prefix(8)
                if top.isEmpty {
                    Text("No clicks yet.").foregroundStyle(.secondary)
                }
                ForEach(Array(top), id: \.key) { bundleID, clicks in
                    LabeledContent {
                        Text(clicks.formatted())
                    } label: {
                        AppNameLabel(bundleID: bundleID, name: appName(bundleID))
                    }
                }
            }
            Section {
                LabeledContent("Seconds saved per click") {
                    Stepper(
                        value: secondsPerClick, in: 0.5...5, step: 0.5,
                        label: { Text(secondsPerClick.wrappedValue.formatted(.number.precision(.fractionLength(1)))) })
                }
                Button("Reset Stats…", role: .destructive) { confirmingReset = true }
                    .confirmationDialog("Reset all usage stats?", isPresented: $confirmingReset) {
                        Button("Reset Stats", role: .destructive) { stats.reset() }
                    } message: {
                        Text("Your click counts and history start again from zero.")
                    }
            } footer: {
                Text("Time saved assumes each keyboard click spares one trip to the mouse.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Clicks per day: one series, so no legend; hover a day for its count.
    @ViewBuilder
    private func clicksChart(_ days: [(date: Date, day: StatsStore.Day)]) -> some View {
        // Reference palette, categorical slot 1, stepped per mode.
        let series = colorScheme == .dark ? Color(hex: 0x3987E5) : Color(hex: 0x2A78D6)
        let selected = selectedDay.flatMap { date in
            days.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("Clicks per day")
                .font(.headline)
            Text(selected.map { "\($0.date.formatted(.dateTime.month().day())): \(clickCount($0.day.clicks))" } ?? " ")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Chart(days, id: \.date) { entry in
                BarMark(
                    x: .value("Day", entry.date, unit: .day), y: .value("Clicks", entry.day.clicks), width: .ratio(0.6)
                )
                .foregroundStyle(series.opacity(selected == nil || selected?.date == entry.date ? 1 : 0.45))
                .cornerRadius(3)
                .accessibilityLabel(entry.date.formatted(.dateTime.month().day()))
                .accessibilityValue(clickCount(entry.day.clicks))
            }
            .chartXSelection(value: $selectedDay)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.25))
                    AxisValueLabel()
                }
            }
            .frame(height: 170)
        }
        .padding(.top, 6)
    }

    private func clickCount(_ count: Int) -> String {
        count == 1 ? "1 click" : "\(count) clicks"
    }

    private func timeSaved(clicks: Int) -> String {
        let seconds = Double(clicks) * settings.settings.stats.secondsPerClick
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3_600 ? [.hour, .minute] : [.minute, .second]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: seconds) ?? "–"
    }

    private var enabled: Binding<Bool> {
        Binding(
            get: { settings.settings.stats.enabled }, set: { value in settings.update { $0.stats.enabled = value } })
    }

    private var secondsPerClick: Binding<Double> {
        Binding(
            get: { settings.settings.stats.secondsPerClick },
            set: { value in settings.update { $0.stats.secondsPerClick = value } })
    }
}

/// One headline number with its name.
private struct StatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}
