// SPDX-License-Identifier: GPL-3.0-or-later

/// Generates the shortest possible prefix-free labels (PLAN.md §4.4).
///
/// Prefix-free means no label is the start of another, so a label fires the moment it's
/// fully typed. Codes are as short as possible: with a 26-letter alphabet, up to 26 elements
/// get one letter each; past that, the least comfortable letters become two-letter prefixes,
/// one at a time, until there are enough labels.
public struct LabelGenerator: Sendable {
    /// Keys under resting fingers first, then the rest by reach. Letters only: punctuation is
    /// reserved for mode keys (`;` shows everything in search) and moves between layouts.
    public static let defaultAlphabet: [Character] = Array("fjdkslaghrueiwoqptyvmcnxbz")

    public let alphabet: [Character]
    private let rank: [Character: Int]

    /// - Precondition: At least two distinct characters.
    public init(alphabet: [Character] = LabelGenerator.defaultAlphabet) {
        precondition(Set(alphabet).count == alphabet.count, "Label alphabet has duplicate characters")
        precondition(alphabet.count >= 2, "Label alphabet needs at least two characters")
        self.alphabet = alphabet
        self.rank = Dictionary(uniqueKeysWithValues: alphabet.enumerated().map { ($1, $0) })
    }

    /// `count` labels, shortest and most comfortable first.
    ///
    /// - Parameter reserved: Labels already taken (stable labels). The result never uses them,
    ///   never starts with one and is never the start of one, so together they stay
    ///   prefix-free. `reserved` itself must be prefix-free.
    public func labels(count: Int, avoiding reserved: Set<String> = []) -> [String] {
        guard count > 0 else { return [] }
        let reserved = reserved.filter { !$0.isEmpty }
        var leaves = alphabet.map { String($0) }

        // A leaf that starts a reserved label can't be used, but its longer forms can: expand it.
        func startsReserved(_ leaf: String) -> Bool {
            reserved.contains { $0.count > leaf.count && $0.hasPrefix(leaf) }
        }
        while let index = leaves.firstIndex(where: startsReserved) {
            let prefix = leaves.remove(at: index)
            leaves += alphabet.map { prefix + String($0) }
        }
        leaves.removeAll { leaf in reserved.contains { leaf.hasPrefix($0) } }

        // If `reserved` already fills the prefix tree (e.g. all 26 single-letter labels), no
        // prefix-free label can be added without changing an existing one.
        guard !leaves.isEmpty else { return [] }

        while leaves.count < count {
            // Expand the least comfortable label among the shortest ones. Every expansion
            // swaps one label for `alphabet.count` labels one character longer.
            let shortest = leaves.map(\.count).min() ?? 1
            let index = leaves.lastIndex { $0.count == shortest } ?? leaves.count - 1
            let prefix = leaves.remove(at: index)
            leaves += alphabet.map { prefix + String($0) }
        }

        let sorted = leaves.sorted { a, b in
            if a.count != b.count { return a.count < b.count }
            return a.map { rank[$0] ?? 0 }.lexicographicallyPrecedes(b.map { rank[$0] ?? 0 })
        }
        return Array(sorted.prefix(count))
    }

    /// Whether two labels clash: equal, or one starts the other.
    public static func conflict(_ a: String, _ b: String) -> Bool {
        a.hasPrefix(b) || b.hasPrefix(a)
    }
}
