// SPDX-License-Identifier: GPL-3.0-or-later

import Observation
import SwiftUI

/// What the search box shows (PLAN.md F2). The mode controller updates it on every keystroke.
@MainActor
@Observable
public final class SearchPillModel {
    public var query = ""
    public var matchCount = 0
    /// Name of the focused match, shown under the query.
    public var focusedName: String?

    public init() {}
}

/// The floating search box: the query, how many controls match, and the keys to use.
public struct SearchPillView: View {
    private let model: SearchPillModel

    public init(model: SearchPillModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                if model.query.isEmpty {
                    Text("Type to find buttons, links and fields")
                        .foregroundStyle(.secondary)
                } else {
                    Text(model.query)
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 16)
                if !model.query.isEmpty {
                    Text(model.matchCount == 1 ? "1 match" : "\(model.matchCount) matches")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(model.matchCount == 0 ? .red : .secondary)
                }
            }
            .font(.system(size: 16, weight: .medium))

            if let name = model.focusedName, !name.isEmpty {
                Text(name)
                    .font(.callout)
                    .foregroundStyle(.green)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Text("↩ click · ⇧↩ right-click · ⌘↩ ⌘-click · ⌥↩ hover · ⇥ next · ⇧+label jump · ? inspect")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 520, alignment: .leading)
        .saladPanelBackground(cornerRadius: 16)
    }
}
