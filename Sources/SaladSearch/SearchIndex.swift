// SPDX-License-Identifier: GPL-3.0-or-later

/// Ranks a fixed set of candidates against changing queries (PLAN.md §4.5). Each candidate's
/// text is prepared once, so re-ranking on every keystroke stays cheap.
public struct SearchIndex: Sendable {
    /// One searchable string of a candidate, and how much a match in it counts.
    public struct Field: Sendable {
        public let text: String
        public let weight: Double

        public init(_ text: String, weight: Double) {
            self.text = text
            self.weight = weight
        }
    }

    private let candidates: [[(prepared: FuzzyMatcher.Prepared, weight: Double)]]
    /// Lower wins when scores tie (e.g. distance from the cursor).
    private let tieBreakers: [Double]

    public init(fields: [[Field]], tieBreakers: [Double]? = nil) {
        candidates = fields.map { list in
            list.compactMap { field in
                let prepared = FuzzyMatcher.Prepared(field.text)
                return prepared.isEmpty ? nil : (prepared, field.weight)
            }
        }
        self.tieBreakers = tieBreakers ?? Array(repeating: 0, count: fields.count)
    }

    public var count: Int { candidates.count }

    /// Indices of matching candidates, best first.
    public func search(_ query: String) -> [Int] {
        let normalized = FuzzyMatcher.normalizeQuery(query)
        guard !normalized.isEmpty else { return [] }

        var scored: [(index: Int, score: Double)] = []
        for (index, fields) in candidates.enumerated() {
            var best: Double?
            for field in fields {
                guard let raw = FuzzyMatcher.score(normalized, in: field.prepared) else { continue }
                best = max(best ?? -.infinity, Double(raw) * field.weight)
            }
            if let best { scored.append((index, best)) }
        }
        scored.sort { a, b in
            a.score != b.score ? a.score > b.score : tieBreakers[a.index] < tieBreakers[b.index]
        }
        return scored.map(\.index)
    }
}
