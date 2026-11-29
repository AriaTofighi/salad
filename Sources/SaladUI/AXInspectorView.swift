// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladAX
import SwiftUI

/// The accessibility inspector window (PLAN.md X11): pick an app, see its focused window's tree
/// and why each element did or didn't get a label. Useful for bug reports.
public struct AXInspectorView: View {
    public typealias Inspect = (pid_t) async -> InspectorWalker.Report

    private let inspect: Inspect
    @State private var apps: [NSRunningApplication] = []
    @State private var selected: pid_t?
    @State private var report: InspectorWalker.Report?
    @State private var loading = false
    @State private var onlyLabelled = false

    public init(initialApp: NSRunningApplication?, inspect: @escaping Inspect) {
        self.inspect = inspect
        _selected = State(initialValue: initialApp?.processIdentifier)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("App", selection: $selected) {
                    Text("Choose an app").tag(pid_t?.none)
                    ForEach(apps, id: \.processIdentifier) { app in
                        Text(app.localizedName ?? app.bundleIdentifier ?? "\(app.processIdentifier)")
                            .tag(pid_t?.some(app.processIdentifier))
                    }
                }
                .frame(maxWidth: 320)
                Button("Refresh", action: load).disabled(selected == nil || loading)
                Toggle("Labelled only", isOn: $onlyLabelled)
                Spacer()
                if loading { ProgressView().controlSize(.small) }
            }
            if let report {
                Text(summary(report)).font(.callout).foregroundStyle(.secondary)
                if let root = report.root {
                    List([filtered(root)].compactMap { $0 }, children: \.children) { node in
                        NodeRow(node: node)
                    }
                    .font(.system(.callout, design: .monospaced))
                } else {
                    Text("This app has no focused window to inspect.").foregroundStyle(.secondary)
                }
            } else {
                Spacer()
            }
        }
        .padding(14)
        .frame(minWidth: 720, minHeight: 520)
        .onAppear {
            apps = NSWorkspace.shared.runningApplications
                .filter {
                    $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
                }
                .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
            if selected != nil { load() }
        }
        .onChange(of: selected) { _, _ in load() }
    }

    private func load() {
        guard let pid = selected else { return }
        loading = true
        Task {
            report = await inspect(pid)
            loading = false
        }
    }

    private func summary(_ report: InspectorWalker.Report) -> String {
        let parts = InspectorWalker.Decision.allCases.compactMap { decision in
            report.counts[decision].map { "\($0) \(decision.rawValue)" }
        }
        let ms =
            Double(report.duration.components.attoseconds) / 1e15 + Double(report.duration.components.seconds) * 1000
        return
            "\(report.nodes) elements in \(String(format: "%.0f", ms)) ms\(report.truncated ? " (stopped early)" : ""): "
            + parts.joined(separator: ", ")
    }

    /// With "Labelled only", keeps labelled elements and the containers leading to them.
    private func filtered(_ node: InspectorWalker.Node) -> InspectorWalker.Node? {
        guard onlyLabelled else { return node }
        var copy = node
        copy.children = node.children?.compactMap(filtered)
        if copy.children?.isEmpty == true { copy.children = nil }
        return node.decision == .labelled || copy.children != nil ? copy : nil
    }
}

private struct NodeRow: View {
    let node: InspectorWalker.Node

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: node.decision == .labelled ? "tag.fill" : "circle")
                .foregroundStyle(node.decision == .labelled ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 14)
            Text(
                node.role.replacingOccurrences(of: "AX", with: "")
                    + (node.subrole.map { ":" + $0.replacingOccurrences(of: "AX", with: "") } ?? ""))
            if let title = node.title {
                Text("“\(title)”").foregroundStyle(.primary).lineLimit(1)
            }
            Spacer()
            Text(node.decision.rawValue).foregroundStyle(node.decision == .labelled ? .green : .secondary)
            if let frame = node.frame {
                Text("\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))×\(Int(frame.height))")
                    .foregroundStyle(.tertiary)
            }
        }
        .help(node.actions.isEmpty ? "No actions" : "Actions: " + node.actions.joined(separator: ", "))
    }
}
