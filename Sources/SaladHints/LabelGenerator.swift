// SPDX-License-Identifier: GPL-3.0-or-later

/// Generates prefix-free labels (PLAN.md §4.4).
///
/// Prefix-free means no label is the start of another, so a label fires the moment it's
/// fully typed. Up to `alphabet.count` elements get one letter each. Past that:
/// - `.uniform` (default): every label gets the same length and uses only as many letters as
///   it needs, favoring the first ones. 30 elements get `ff fj fd fk fs fl jf jj …`, so
///   neighbors share a first letter and the labels stay on the most comfortable keys.
/// - `.shortest`: as many one-letter labels as possible; the last letters become two-letter
///   prefixes, one at a time. Fewer keystrokes, but mixed lengths look less orderly.
public struct LabelGenerator: Sendable {
    /// Keys under resting fingers first, then the rest by reach. Letters only: punctuation is
    /// reserved for mode keys (`;` shows everything in search) and moves between layouts.
    public static let defaultAlphabet: [Character] = Array("fjdkslaghrueiwoqptyvmcnxbz")

    public enum Length: Sendable {
        case uniform, shortest
    }

    public let alphabet: [Character]
    public let length: Length
    private let rank: [Character: Int]

    /// - Precondition: At least two distinct characters.
    public init(alphabet: [Character] = LabelGenerator.defaultAlphabet, length: Length = .uniform) {
        precondition(Set(alphabet).count == alphabet.count, "Label alphabet has duplicate characters")
        precondition(alphabet.count >= 2, "Label alphabet needs at least two characters")
        self.alphabet = alphabet
        self.length = length
        self.rank = Dictionary(uniqueKeysWithValues: alphabet.enumerated().map { ($1, $0) })
    }

    /// `count` labels in alphabet order, shaped by `length`.
    ///
    /// - Parameter reserved: Labels already taken (stable labels). The result never uses them,
    ///   never starts with one and is never the start of one, so together they stay
    ///   prefix-free. `reserved` itself must be prefix-free.
    /// - Parameter minimumLength: With `.uniform`, the shortest label to hand out, so labels
    ///   added to ones already on screen can match their length.
    public func labels(count: Int, avoiding reserved: Set<String> = [], minimumLength: Int = 1) -> [String] {
        guard count > 0 else { return [] }
        if length == .shortest { return shortestLabels(count: count, avoiding: reserved) }
        let reserved = Reserved(reserved.filter { !$0.isEmpty })
        let deepestReserved = reserved.deepest
        let n = alphabet.count

        var size = max(1, minimumLength)
        while true {
            // The fewest letters per position that could cover `count` at this size.
            var letters = 2
            while letters < n && power(letters, size) < count { letters += 1 }
            if size == 1 { letters = n }

            var freeAtFullWidth = 0
            for width in letters...n {
                let found = candidates(length: size, letters: width, limit: count, reserved: reserved)
                if found.count == count { return found }
                if width == n { freeAtFullWidth = found.count }
            }
            // Below the deepest reserved label, every free label has `n` free children, so if
            // nothing is free here, nothing ever will be: `reserved` fills the prefix tree.
            if size >= deepestReserved && freeAtFullWidth == 0 { return [] }
            size += 1
        }
    }

    /// `.shortest`: start from one-letter labels and split the least comfortable shortest label
    /// into `alphabet.count` longer ones until there are enough.
    private func shortestLabels(count: Int, avoiding reserved: Set<String>) -> [String] {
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

        // If `reserved` already fills the prefix tree, no prefix-free label can be added.
        guard !leaves.isEmpty else { return [] }

        while leaves.count < count {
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

    /// Up to `limit` labels of `length` characters drawn from the first `letters` letters, in
    /// alphabet order, skipping any that clash with `reserved`.
    private func candidates(length: Int, letters: Int, limit: Int, reserved: Reserved) -> [String] {
        let pool = Array(alphabet.prefix(letters))
        var result: [String] = []
        var digits = Array(repeating: 0, count: length)
        while result.count < limit {
            let label = String(digits.map { pool[$0] })
            if !reserved.clashes(with: label) { result.append(label) }
            // Odometer increment, last position fastest.
            var position = length - 1
            while position >= 0 {
                digits[position] += 1
                if digits[position] < letters { break }
                digits[position] = 0
                position -= 1
            }
            if position < 0 { break }
        }
        return result
    }

    /// Reserved labels, indexed so a clash check doesn't scan them all.
    private struct Reserved {
        let labels: Set<String>
        /// Every proper prefix of a reserved label.
        let prefixes: Set<String>
        let deepest: Int

        init(_ labels: Set<String>) {
            self.labels = labels
            var prefixes = Set<String>()
            for label in labels {
                for end in label.indices.dropFirst() { prefixes.insert(String(label[..<end])) }
            }
            self.prefixes = prefixes
            deepest = labels.map(\.count).max() ?? 0
        }

        /// Whether `label` equals, starts or is started by a reserved label.
        func clashes(with label: String) -> Bool {
            if labels.isEmpty { return false }
            if prefixes.contains(label) { return true }
            var end = label.startIndex
            while end < label.endIndex {
                end = label.index(after: end)
                if labels.contains(String(label[..<end])) { return true }
            }
            return false
        }
    }

    private func power(_ base: Int, _ exponent: Int) -> Int {
        var result = 1
        for _ in 0..<exponent {
            result *= base
            if result > Int(Int32.max) { return result }
        }
        return result
    }

    /// Whether two labels clash: equal, or one starts the other.
    public static func conflict(_ a: String, _ b: String) -> Bool {
        a.hasPrefix(b) || b.hasPrefix(a)
    }
}
