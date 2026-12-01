// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import SaladHints

@Suite("LabelGenerator")
struct LabelGeneratorTests {
    let generator = LabelGenerator()

    func isPrefixFree(_ labels: [String]) -> Bool {
        let sorted = labels.sorted()
        return zip(sorted, sorted.dropFirst()).allSatisfy { !$1.hasPrefix($0) }
    }

    @Test("zero and small counts")
    func smallCounts() {
        #expect(generator.labels(count: 0).isEmpty)
        #expect(generator.labels(count: 1) == ["f"])
        #expect(generator.labels(count: 4) == ["f", "j", "d", "k"])
    }

    @Test("up to the alphabet size, every label is one letter")
    func singleLetters() {
        let labels = generator.labels(count: 26)
        #expect(labels.count == 26)
        #expect(labels.allSatisfy { $0.count == 1 })
    }

    @Test("past the alphabet, every label has the same length", arguments: [27, 30, 100, 676, 677, 2_000])
    func uniformLength(count: Int) {
        let labels = generator.labels(count: count)
        #expect(Set(labels.map(\.count)).count == 1)
        #expect(isPrefixFree(labels))
    }

    @Test("two-letter labels stay on the first letters and group by first letter")
    func comfortableGroups() {
        // 30 labels fit in 6 × 6, so only f j d k s l are used.
        let labels = generator.labels(count: 30)
        #expect(Array(labels.prefix(8)) == ["ff", "fj", "fd", "fk", "fs", "fl", "jf", "jj"])
        #expect(labels.allSatisfy { $0.allSatisfy("fjdksl".contains) })
    }

    @Test("labels are unique, prefix-free and minimal", arguments: [2, 26, 27, 50, 200, 676, 677, 2_000, 8_000])
    func properties(count: Int) {
        let labels = generator.labels(count: count)
        #expect(labels.count == count)
        #expect(Set(labels).count == count)
        #expect(isPrefixFree(labels))
        // Minimal length: 26^L must be the smallest power covering the count.
        var minimal = 1
        var capacity = 26
        while capacity < count {
            capacity *= 26
            minimal += 1
        }
        #expect(labels.map(\.count).max() == minimal)
    }

    @Test("shorter labels come first")
    func shortFirst() {
        let lengths = generator.labels(count: 300).map(\.count)
        #expect(lengths == lengths.sorted())
    }

    @Test("an alphabetical alphabet gives alphabetical labels")
    func alphabetical() {
        let abc = LabelGenerator(alphabet: Array("abcdefghijklmnopqrstuvwxyz"))
        #expect(abc.labels(count: 5) == ["a", "b", "c", "d", "e"])
        #expect(Array(abc.labels(count: 30).prefix(7)) == ["aa", "ab", "ac", "ad", "ae", "af", "ba"])
    }

    @Test("reserved labels are avoided, and the whole set stays prefix-free", arguments: [1, 5, 26, 40, 300])
    func reserved(count: Int) {
        let reserved: Set<String> = ["fj", "dk", "zz"]
        let labels = generator.labels(count: count, avoiding: reserved)
        #expect(labels.count == count)
        #expect(labels.allSatisfy { label in !reserved.contains { LabelGenerator.conflict(label, $0) } })
        #expect(isPrefixFree(labels + reserved))
    }

    @Test("a reserved two-letter label costs its first letter only that prefix")
    func reservedCost() {
        // "fj" reserved: "f" can't be a label any more, but the other letters can.
        let labels = generator.labels(count: 25, avoiding: ["fj"])
        #expect(!labels.contains("f"))
        #expect(labels.contains("j"))
        #expect(labels.allSatisfy { $0.count == 1 })
    }

    @Test("conflicts are equality or a shared start")
    func conflicts() {
        #expect(LabelGenerator.conflict("f", "fj"))
        #expect(LabelGenerator.conflict("fj", "f"))
        #expect(LabelGenerator.conflict("fj", "fj"))
        #expect(!LabelGenerator.conflict("fj", "fk"))
    }

    @Test("a custom alphabet is respected")
    func customAlphabet() {
        let custom = LabelGenerator(alphabet: ["a", "b"])
        #expect(custom.labels(count: 2) == ["a", "b"])
        #expect(custom.labels(count: 3) == ["aa", "ab", "ba"])
    }

    @Test("returns empty without crashing when reserved labels fill the prefix tree", arguments: [26, 676])
    func saturatedReserved(existingCount: Int) {
        let existing = generator.labels(count: existingCount)
        #expect(existing.count == existingCount)
        #expect(generator.labels(count: 1, avoiding: Set(existing)).isEmpty)
        #expect(generator.labels(count: 5, avoiding: Set(existing)).isEmpty)
    }

    @Test("returns empty without crashing for a saturated custom alphabet")
    func saturatedCustomAlphabet() {
        let custom = LabelGenerator(alphabet: ["a", "b"])
        let existing = custom.labels(count: 4)
        #expect(custom.labels(count: 1, avoiding: Set(existing)).isEmpty)
        #expect(custom.labels(count: 1, avoiding: ["a", "ba", "bb"]).isEmpty)
    }
}

@Suite("LabelGenerator, shortest")
struct ShortestLabelGeneratorTests {
    let generator = LabelGenerator(length: .shortest)

    func isPrefixFree(_ labels: [String]) -> Bool {
        let sorted = labels.sorted()
        return zip(sorted, sorted.dropFirst()).allSatisfy { !$1.hasPrefix($0) }
    }

    @Test("one past the alphabet needs exactly two two-letter labels")
    func justOverAlphabet() {
        let labels = generator.labels(count: 27)
        #expect(labels.filter { $0.count == 1 }.count == 25)
        #expect(labels.filter { $0.count == 2 }.count == 2)
        #expect(isPrefixFree(labels))
    }

    @Test("the least comfortable letters become prefixes, not the home keys")
    func expandsWorstFirst() {
        let labels = generator.labels(count: 30)
        #expect(labels.contains("f"))
        #expect(!labels.contains("z"))
        #expect(labels.contains { $0.hasPrefix("z") })
    }

    @Test("labels are unique and prefix-free, with or without reserved ones", arguments: [5, 50, 700])
    func properties(count: Int) {
        let reserved: Set<String> = ["fj", "dk"]
        let labels = generator.labels(count: count, avoiding: reserved)
        #expect(labels.count == count)
        #expect(Set(labels).count == count)
        #expect(isPrefixFree(labels + reserved))
    }
}

@Suite("LabelMatcher")
struct LabelMatcherTests {
    @Test("narrows, then matches the full label")
    func narrowAndMatch() {
        var matcher = LabelMatcher(labels: ["f", "j", "zf", "zj", "zd"])
        let r1 = matcher.type("z")
        #expect(r1 == .narrowed(remaining: 3))
        let r2 = matcher.type("j")
        #expect(r2 == .matched(3))
    }

    @Test("a single letter label matches immediately")
    func singleLetter() {
        var matcher = LabelMatcher(labels: ["f", "j"])
        let r3 = matcher.type("j")
        #expect(r3 == .matched(1))
    }

    @Test("an impossible key is rejected and changes nothing")
    func rejects() {
        var matcher = LabelMatcher(labels: ["f", "zf", "zj"])
        _ = matcher.type("z")
        let r4 = matcher.type("q")
        #expect(r4 == .rejected)
        #expect(matcher.typed == "z")
        #expect(matcher.candidates == [1, 2])
    }

    @Test("backspace widens the candidates again")
    func backspace() {
        var matcher = LabelMatcher(labels: ["f", "zf", "zj"])
        _ = matcher.type("z")
        matcher.backspace()
        #expect(matcher.typed.isEmpty)
        #expect(matcher.candidates == [0, 1, 2])
        matcher.backspace()  // no-op when empty
        #expect(matcher.typed.isEmpty)
    }
}
