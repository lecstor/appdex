import Foundation
import Testing
@testable import AppdexCore

@Suite struct AppDisambiguatorTests {
    private func app(_ path: String, name: String) -> AppEntry {
        AppEntry(url: URL(fileURLWithPath: path), name: name, bundleID: nil)
    }

    /// Mimics Finder: strips `.localized`, otherwise the last path component.
    private func displayName(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.hasSuffix(".localized") ? String(last.dropLast(".localized".count)) : last
    }

    @Test func uniqueNamesGetNoSubtitle() {
        let apps = [app("/Applications/Safari.app", name: "Safari"),
                    app("/Applications/Notes.app", name: "Notes")]
        #expect(AppDisambiguator.subtitles(for: apps, homeDirectory: "/Users/me", folderDisplayName: displayName).isEmpty)
    }

    @Test func sameNameUsesParentFolderName() {
        let desktop = app("/Applications/Claude.app", name: "Claude")
        let web = app("/Users/me/Applications/Chrome Apps.localized/Claude.app", name: "Claude")
        let subtitles = AppDisambiguator.subtitles(
            for: [desktop, web], homeDirectory: "/Users/me", folderDisplayName: displayName)
        #expect(subtitles[desktop.id] == "Applications")
        #expect(subtitles[web.id] == "Chrome Apps")
    }

    @Test func collidingFolderNamesFallBackToTildePaths() {
        let system = app("/Applications/Tool.app", name: "Tool")
        let user = app("/Users/me/Applications/Tool.app", name: "tool")  // case-insensitive
        let subtitles = AppDisambiguator.subtitles(
            for: [system, user], homeDirectory: "/Users/me/", folderDisplayName: displayName)
        #expect(subtitles[system.id] == "/Applications")
        #expect(subtitles[user.id] == "~/Applications")
    }

    @Test func sameFolderFallsBackToFileName() {
        // Two bundles whose localized display names match, side by side.
        let a = app("/Applications/Foo.app", name: "Foo")
        let b = app("/Applications/Foo Localized.app", name: "Foo")
        let c = app("/Users/me/Applications/Foo.app", name: "Foo")
        let subtitles = AppDisambiguator.subtitles(
            for: [a, b, c], homeDirectory: "/Users/me", folderDisplayName: displayName)
        #expect(subtitles[a.id] == "Foo.app")
        #expect(subtitles[b.id] == "Foo Localized.app")
        #expect(subtitles[c.id] == "~/Applications")
    }

    @Test func defaultFolderNameStripsLocalized() {
        #expect(AppDisambiguator.folderName("/Users/me/Applications/Chrome Apps.localized") == "Chrome Apps")
        #expect(AppDisambiguator.folderName("/Applications") == "Applications")
        #expect(AppDisambiguator.folderName("/Applications/Utilities/") == "Utilities")
    }

    @Test func abbreviateOnlyMatchesWholeHomeComponent() {
        #expect(AppDisambiguator.abbreviate("/Users/me", home: "/Users/me") == "~")
        #expect(AppDisambiguator.abbreviate("/Users/me/Apps", home: "/Users/me") == "~/Apps")
        #expect(AppDisambiguator.abbreviate("/Users/meg/Apps", home: "/Users/me") == "/Users/meg/Apps")
    }
}
