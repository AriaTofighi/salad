// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import SaladSearch

@Suite("FuzzyMatcher")
struct FuzzyMatcherTests {
    func score(_ query: String, _ text: String) -> Int? {
        FuzzyMatcher.score(FuzzyMatcher.normalizeQuery(query), in: FuzzyMatcher.Prepared(text))
    }

    @Test("case, spaces and diacritics are ignored")
    func ignores() {
        #expect(score("savefile", "Save File") != nil)
        #expect(score("SAVE", "save") != nil)
        #expect(score("cafe", "Café") != nil)
        #expect(score("save file", "SaveFile") != nil)
    }

    @Test("characters must appear in order")
    func order() {
        #expect(score("ab", "a b") != nil)
        #expect(score("ba", "ab") == nil)
        #expect(score("xyz", "Save") == nil)
        #expect(score("", "Save") == nil)
    }

    @Test("exact beats prefix beats a match inside the text")
    func exactPrefixInside() throws {
        let exact = try #require(score("save", "Save"))
        let prefix = try #require(score("save", "Save As…"))
        let inside = try #require(score("save", "Autosave"))
        #expect(exact > prefix)
        #expect(prefix > inside)
    }

    @Test("word starts beat scattered letters")
    func wordStarts() throws {
        let initials = try #require(score("np", "New Playlist"))
        let scattered = try #require(score("np", "Unpin"))
        #expect(initials > scattered)
    }

    @Test("contiguous beats scattered")
    func contiguous() throws {
        let contiguous = try #require(score("set", "Settings"))
        let scattered = try #require(score("set", "Select Text"))
        #expect(contiguous > scattered)
    }
}

@Suite("SearchIndex")
struct SearchIndexTests {
    func index(_ titles: [String], tie: [Double]? = nil) -> SearchIndex {
        SearchIndex(fields: titles.map { [SearchIndex.Field($0, weight: 1)] }, tieBreakers: tie)
    }

    @Test("ranks best match first and drops non-matches")
    func ranking() {
        let titles = ["Autosave", "Save", "Open", "Save As…"]
        #expect(index(titles).search("save") == [1, 3, 0])
    }

    @Test("empty or whitespace query matches nothing")
    func empty() {
        #expect(index(["Save"]).search("").isEmpty)
        #expect(index(["Save"]).search("   ").isEmpty)
    }

    @Test("ties go to the lower tie-breaker")
    func ties() {
        #expect(index(["OK", "OK"], tie: [50, 10]).search("ok") == [1, 0])
    }

    @Test("field weights favour titles over help text")
    func weights() {
        let fields: [[SearchIndex.Field]] = [
            [SearchIndex.Field("Close", weight: 1), SearchIndex.Field("Delete the file", weight: 0.6)],
            [SearchIndex.Field("Delete", weight: 1)],
        ]
        #expect(SearchIndex(fields: fields).search("delete") == [1, 0])
    }
}
