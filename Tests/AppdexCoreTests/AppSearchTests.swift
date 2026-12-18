import Foundation
import Testing
@testable import AppdexCore

@Suite struct AppSearchTests {
    private func app(_ name: String, aliases: [String] = []) -> AppEntry {
        AppEntry(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: nil, aliases: aliases)
    }

    @Test func emptyQueryReturnsInputOrder() {
        let apps = [app("A"), app("B"), app("C")]
        #expect(AppSearch.rank(apps, query: "  ") == apps)
    }

    @Test func ranksBetterMatchesFirst() {
        let apps = [app("Visual Studio Code"), app("Xcode"), app("Codex"), app("Calculator")]
        let names = AppSearch.rank(apps, query: "code").map(\.name)
        #expect(names.first == "Codex")
        #expect(Set(names) == ["Codex", "Visual Studio Code", "Xcode"])
    }

    @Test func matchesAliases() {
        let apps = [app("Code", aliases: ["Visual Studio Code"])]
        #expect(AppSearch.rank(apps, query: "visual").map(\.name) == ["Code"])
    }

    @Test func usageBreaksTiesButNotQuality() {
        let mailbox = app("Mailbox")
        let mail = app("Mail")
        let maps = app("Maps")
        // Equal-quality prefix matches: usage decides.
        let tie = AppSearch.rank([mail, maps], query: "ma", usage: [maps.id: 5])
        #expect(tie.first == maps)
        // An exact name still beats a heavily used prefix match. Both must
        // match the query, or this proves nothing about the usage cap.
        let quality = AppSearch.rank([mailbox, mail], query: "mail", usage: [mailbox.id: 1_000])
        #expect(quality.map(\.name) == ["Mail", "Mailbox"])
    }

    @Test func extremeStoredCountsDoNotCrashOrInvertRanking() {
        // Counts are user-editable (`defaults write`). Int.max used to trap on
        // `launches * 15`; negative counts must not push an app down.
        let mail = app("Mail")
        let maps = app("Maps")
        let huge = AppSearch.rank([mail, maps], query: "ma", usage: [maps.id: .max])
        #expect(huge.first == maps)
        let negative = AppSearch.rank([mail, maps], query: "ma", usage: [mail.id: .min])
        #expect(negative.map(\.name) == ["Mail", "Maps"])
    }
}
