// SPDX-License-Identifier: GPL-3.0-or-later

import Observation
import SwiftUI

/// What the menu command palette shows (PLAN.md X2).
@MainActor
@Observable
public final class PaletteModel {
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: Int
        public let path: [String]
        public let shortcut: String?
        public let isEnabled: Bool

        public init(id: Int, path: [String], shortcut: String?, isEnabled: Bool) {
            self.id = id
            self.path = path
            self.shortcut = shortcut
            self.isEnabled = isEnabled
        }
    }

    public var appName = ""
    public var query = ""
    public var rows: [Row] = []
    public var selected = 0
    public var isIndexing = false
    public var total = 0

    public init() {}
}

/// The palette: search every menu command of the front app and run it.
public struct PaletteView: View {
    private let model: PaletteModel

    public init(model: PaletteModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "filemenu.and.selection")
                    .foregroundStyle(.secondary)
                Text(model.query.isEmpty ? placeholder : model.query)
                    .foregroundStyle(model.query.isEmpty ? .secondary : .primary)
                Spacer()
                if model.isIndexing {
                    ProgressView().controlSize(.small)
                } else {
                    Text(model.total == 1 ? "1 command" : "\(model.total) commands")
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
            .font(.system(size: 16, weight: .medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if !model.rows.isEmpty {
                Divider()
                VStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        HStack {
                            Text(row.path.dropLast().joined(separator: " › "))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if row.path.count > 1 { Text("›").foregroundStyle(.tertiary) }
                            Text(row.path.last ?? "")
                                .fontWeight(.medium)
                                .lineLimit(1)
                            Spacer()
                            if let shortcut = row.shortcut {
                                Text(shortcut).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
                            }
                        }
                        .opacity(row.isEnabled ? 1 : 0.45)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            index == model.selected ? Color.accentColor.opacity(0.25) : .clear,
                            in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(6)
            }

            Text("↩ run · ↑↓ ⇥ choose · esc close")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .padding(.top, model.rows.isEmpty ? 0 : 2)
        }
        .frame(width: 620, alignment: .leading)
        .saladPanelBackground(cornerRadius: 16)
    }

    private var placeholder: String {
        model.appName.isEmpty ? "Search menus" : "Search \(model.appName)'s menus"
    }
}
