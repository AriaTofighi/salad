// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The key reminder shown while scroll mode is on (PLAN.md F5).
public struct ScrollHintView: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 14) {
            hint("h j k l", "scroll")
            hint("⇧", "faster")
            hint("d u", "half page")
            hint("gg G", "top / bottom")
            hint("⇥ 0–9", "area")
            hint("esc", "done")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .fixedSize()
        .saladPanelBackground(cornerRadius: 12)
    }

    private func hint(_ keys: String, _ meaning: String) -> some View {
        HStack(spacing: 4) {
            Text(keys).font(.system(size: 12, weight: .semibold, design: .monospaced))
            Text(meaning).foregroundStyle(.secondary)
        }
    }
}
