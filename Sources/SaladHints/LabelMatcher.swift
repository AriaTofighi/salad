// SPDX-License-Identifier: GPL-3.0-or-later

/// Narrows a set of prefix-free labels as the user types (PLAN.md §4.4, "Typing").
public struct LabelMatcher: Sendable {
    public enum Outcome: Sendable, Equatable {
        /// More than one label still starts with what's typed.
        case narrowed(remaining: Int)
        /// What's typed is exactly this label (an index into `labels`).
        case matched(Int)
        /// Nothing starts with that; the keystroke was rejected and `typed` is unchanged.
        case rejected
    }

    public let labels: [String]
    public private(set) var typed = ""

    public init(labels: [String]) {
        self.labels = labels
    }

    /// Indices of labels that start with what's typed so far.
    public var candidates: [Int] {
        labels.indices.filter { labels[$0].hasPrefix(typed) }
    }

    public mutating func type(_ character: Character) -> Outcome {
        let next = typed + String(character)
        let matching = labels.indices.filter { labels[$0].hasPrefix(next) }
        guard !matching.isEmpty else { return .rejected }
        typed = next
        if matching.count == 1, labels[matching[0]] == next { return .matched(matching[0]) }
        return .narrowed(remaining: matching.count)
    }

    public mutating func backspace() {
        if !typed.isEmpty { typed.removeLast() }
    }

    /// The single remaining candidate, if typing has narrowed it to one.
    public var onlyCandidate: Int? {
        let remaining = candidates
        return remaining.count == 1 ? remaining[0] : nil
    }
}
