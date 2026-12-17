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
        let messages = app("Messages")
        let mail = app("Mail")
        let maps = app("Maps")
        // Equal-quality prefix matches: usage decides.
        let tie = AppSearch.rank([mail, maps], query: "ma", usage: [maps.id: 5])
        #expect(tie.first == maps)
        // An exact name still beats a heavily used prefix match.
        let quality = AppSearch.rank([messages, mail], query: "mail", usage: [messages.id: 1_000])
        #expect(quality.first == mail)
    }
}
