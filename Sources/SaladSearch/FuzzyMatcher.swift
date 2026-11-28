// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// fzf-style fuzzy scoring (PLAN.md §4.5).
///
/// Case, diacritics and spaces are ignored: "savefile" matches "Save File" with no gap.
/// Matches score higher when they're contiguous, start words, or start the text.
public enum FuzzyMatcher {
    /// Text prepared once for repeated scoring: folded characters with whitespace removed, plus
    /// which of them start a word in the original text.
    public struct Prepared: Sendable {
        public let characters: [Character]
        public let wordStarts: [Bool]

        public init(_ text: String) {
            var characters: [Character] = []
            var wordStarts: [Bool] = []
            var previous: Character?
            for original in text {
                defer { previous = original }
                guard !original.isWhitespace else { continue }
                let startsWord: Bool
                if let previous {
                    // After a space or punctuation, or a lower→upper camelCase step.
                    startsWord =
                        !(previous.isLetter || previous.isNumber)
                        || (previous.isLowercase && original.isUppercase)
                } else {
                    startsWord = true
                }
                for folded in FuzzyMatcher.fold(original) {
                    characters.append(folded)
                    wordStarts.append(startsWord && folded == FuzzyMatcher.fold(original).first)
                }
            }
            self.characters = characters
            self.wordStarts = wordStarts
        }

        public var isEmpty: Bool { characters.isEmpty }
    }

    /// The query as matched: folded, whitespace removed.
    public static func normalizeQuery(_ query: String) -> [Character] {
        query.filter { !$0.isWhitespace }.flatMap { fold($0) }
    }

    /// Scores `query` against `text`. `nil` means not every query character was found in order.
    public static func score(_ query: [Character], in text: Prepared) -> Int? {
        guard let first = query.first, query.count <= text.characters.count else { return nil }
        var best: Int?
        var starts = 0

        for start in text.characters.indices where text.characters[start] == first {
            starts += 1
            if starts > 24 { break }  // enough alignments to find a good one
            if let score = scoreGreedy(query, in: text, from: start) {
                best = max(best ?? .min, score)
            }
        }
        return best
    }

    // MARK: Scoring

    static let perCharacter = 10
    static let wordStartBonus = 8
    static let consecutiveBonus = 6
    static let textStartBonus = 12
    static let exactBonus = 30
    static let prefixBonus = 15

    private static func scoreGreedy(_ query: [Character], in text: Prepared, from start: Int) -> Int? {
        let chars = text.characters
        var score = 0
        var position = start
        var previousMatch = -2

        for (offset, wanted) in query.enumerated() {
            if offset > 0 {
                guard let found = chars[position...].firstIndex(of: wanted) else { return nil }
                position = found
            }
            score += perCharacter
            if text.wordStarts[position] { score += wordStartBonus }
            if position == previousMatch + 1 {
                score += consecutiveBonus
            } else if offset > 0 {
                score -= min(position - previousMatch - 1, 3)  // small, capped gap penalty
            }
            previousMatch = position
            position += 1
            if offset < query.count - 1, position >= chars.count { return nil }
        }

        if start == 0 {
            score += textStartBonus
            if previousMatch == query.count - 1 {
                score += query.count == chars.count ? exactBonus : prefixBonus
            }
        } else {
            score -= min(start / 4, 5)
        }
        return score
    }

    static func fold(_ character: Character) -> [Character] {
        Array(String(character).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased())
    }
}
