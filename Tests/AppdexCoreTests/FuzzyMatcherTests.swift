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

    /// Scores in the fuzzy (subsequence) tier, below substring hits.
    private let fuzzyTier = 1..<6_000

    @Test func punctuationInQueryStillFuzzyMatches() throws {
        // Neither query is a prefix, word prefix, initials or substring of its
        // candidate, so these only match because punctuation is stripped for
        // the fuzzy tier.
        let xcode = try #require(FuzzyMatcher.score(query: "xc-b", candidate: "Xcode-beta"))
        let builder = try #require(FuzzyMatcher.score(query: "c+b", candidate: "C++ Builder"))
        #expect(fuzzyTier.contains(xcode))
        #expect(fuzzyTier.contains(builder))
        // Punctuation-only queries don't match everything.
        #expect(FuzzyMatcher.score(query: "--", candidate: "Safari") == nil)
        // "c+" must not degrade to a fuzzy "c" that matches nearly everything...
        #expect(FuzzyMatcher.score(query: "c+", candidate: "Visual Studio Code") == nil)
        // ...but still finds real prefix hits, and a plain "c" still fuzzy-matches.
        #expect(FuzzyMatcher.score(query: "c+", candidate: "C++ Builder") != nil)
        #expect(FuzzyMatcher.score(query: "c", candidate: "Music") != nil)
    }

    @Test func fuzzyFindsBestAlignmentNotFirstOccurrence() throws {
        // Greedy matching takes the "s" in "viSual"; the best alignment uses
        // the word starts "Studio" and "Preview".
        let words = FuzzyMatcher.splitWords("Visual Studio Preview")
        let score = try #require(FuzzyMatcher.subsequenceScore(query: ["s", "p"], words: words))
        // "visualstudiopreview": S@6 and P@12 are word starts (2 × 40), minus
        // the 6-character gap. Greedy (s@2) would have scored only 10 + 40 - 10.
        #expect(score == 74)
    }

    @Test func fuzzyPrefersWordStartsAndRuns() throws {
        // Same length (13), so the length penalty is equal and only structure
        // differs: "Google Chrome" has word starts G/C and runs "go"/"chr";
        // the decoy has the same letters scattered mid-word.
        let structured = try #require(FuzzyMatcher.score(query: "gochr", candidate: "Google Chrome"))
        let scattered = try #require(FuzzyMatcher.score(query: "gochr", candidate: "Xgxoxcxhxrxxx"))
        #expect(fuzzyTier.contains(structured) && fuzzyTier.contains(scattered))
        #expect(structured - scattered >= 100)
    }

    @Test func hugeNamesStayFast() {
        // An Info.plist can declare a name of any length; fuzzy scoring is
        // O(query × name²) and runs per keystroke, so it must be bounded.
        let name = String(repeating: "a", count: 100_000) + "b"
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            _ = FuzzyMatcher.score(query: "abcdefghijklmnopq", candidate: name)
        }
        #expect(elapsed < .milliseconds(500))
    }
}
