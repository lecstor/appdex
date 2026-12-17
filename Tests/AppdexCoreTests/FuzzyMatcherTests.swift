import Testing
@testable import AppdexCore

@Suite struct FuzzyMatcherTests {
    @Test func emptyQueryMatchesEverything() {
        #expect(FuzzyMatcher.score(query: "", candidate: "Safari") == 0)
        #expect(FuzzyMatcher.score(query: "   ", candidate: "Safari") == 0)
    }

    @Test func nonMatchReturnsNil() {
        #expect(FuzzyMatcher.score(query: "xyz", candidate: "Safari") == nil)
        #expect(FuzzyMatcher.score(query: "ifas", candidate: "Safari") == nil)
    }

    @Test func caseAndDiacriticsInsensitive() {
        #expect(FuzzyMatcher.score(query: "SAFARI", candidate: "Safari") != nil)
        #expect(FuzzyMatcher.score(query: "cafe", candidate: "Café Mocha") != nil)
    }

    @Test func tiersAreOrdered() throws {
        let exact = try #require(FuzzyMatcher.score(query: "notes", candidate: "Notes"))
        let prefix = try #require(FuzzyMatcher.score(query: "not", candidate: "Notes"))
        let laterWord = try #require(FuzzyMatcher.score(query: "code", candidate: "Visual Studio Code"))
        let initials = try #require(FuzzyMatcher.score(query: "vsc", candidate: "Visual Studio Code"))
        let substring = try #require(FuzzyMatcher.score(query: "fari", candidate: "Safari"))
        let fuzzy = try #require(FuzzyMatcher.score(query: "sfr", candidate: "Safari"))

        #expect(exact > prefix)
        #expect(prefix > laterWord)
        #expect(laterWord > initials)
        #expect(initials > substring)
        #expect(substring > fuzzy)
    }

    @Test func spacesInQueryAreIgnored() {
        #expect(FuzzyMatcher.score(query: "system set", candidate: "System Settings") != nil)
        #expect(FuzzyMatcher.score(query: "systemsettings", candidate: "System Settings") == 10_000)
    }

    @Test func camelCaseInitials() {
        #expect(FuzzyMatcher.splitWords("TablePlus") == ["table", "plus"])
        #expect(FuzzyMatcher.splitWords("Xcode-beta 2") == ["xcode", "beta", "2"])
        #expect(FuzzyMatcher.splitWords("iTerm") == ["i", "term"])
        let tp = FuzzyMatcher.score(query: "tp", candidate: "TablePlus")
        #expect(tp != nil && tp! >= 7_000)
    }

    @Test func fuzzyPrefersWordStartsAndRuns() throws {
        // "gc" hits word starts in "Google Chrome" but only scattered letters elsewhere.
        let wordStarts = try #require(FuzzyMatcher.score(query: "gochr", candidate: "Google Chrome"))
        let scattered = try #require(FuzzyMatcher.score(query: "gochr", candidate: "Gobble Cheese Roller"))
        #expect(wordStarts > scattered)
    }
}
