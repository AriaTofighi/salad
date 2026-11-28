// SPDX-License-Identifier: GPL-3.0-or-later

import Observation
import SwiftUI

/// What the inspector shows about the focused element (PLAN.md F4): everything Salad can
/// search by, so you learn what to type.
@MainActor
@Observable
public final class InspectorModel {
    public var rows: [Row] = []

    public struct Row: Identifiable, Sendable, Equatable {
        public let name: String
        public let value: String
        public var id: String { name }

        public init(_ name: String, _ value: String) {
            self.name = name
            self.value = value
        }
    }

    public init() {}
}

public struct InspectorView: View {
    private let model: InspectorModel

    public init(model: InspectorModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Inspector")
                .font(.headline)
                .padding(.bottom, 4)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 3) {
                ForEach(model.rows) { row in
                    GridRow {
                        Text(row.name)
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(row.value)
                            .textSelection(.disabled)
                            .lineLimit(2)
                    }
                }
            }
            .font(.system(size: 12))
            Text("? to close")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .padding(14)
        .frame(width: 360, alignment: .leading)
        .saladPanelBackground(cornerRadius: 14)
    }
}
