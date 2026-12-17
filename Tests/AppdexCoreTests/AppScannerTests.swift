import Foundation
import Testing
@testable import AppdexCore

@Suite struct AppScannerTests {
    /// Creates a throwaway directory tree; removed when the test finishes.
    final class Sandbox {
        let root: URL
        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("appdex-tests-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
        deinit { try? FileManager.default.removeItem(at: root) }

        @discardableResult
        func makeApp(_ relativePath: String, info: [String: String] = [:]) throws -> URL {
            let url = root.appendingPathComponent(relativePath, isDirectory: true)
            let contents = url.appendingPathComponent("Contents", isDirectory: true)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
            return url
        }
    }

    @Test func findsAppsAndSortsByName() throws {
        let box = try Sandbox()
        try box.makeApp("Zebra.app", info: ["CFBundleIdentifier": "test.zebra"])
        try box.makeApp("alpha.app", info: ["CFBundleIdentifier": "test.alpha"])
        try FileManager.default.createDirectory(
            at: box.root.appendingPathComponent("NotAnApp"), withIntermediateDirectories: true)

        let apps = AppScanner(roots: [box.root]).scan()
        #expect(apps.map(\.name) == ["alpha", "Zebra"])
        #expect(apps.first?.bundleID == "test.alpha")
    }

    @Test func descendsIntoFoldersButNotIntoBundles() throws {
        let box = try Sandbox()
        try box.makeApp("Utilities/Terminalish.app")
        // A helper app nested inside another bundle must not be listed.
        try box.makeApp("Host.app")
        try box.makeApp("Host.app/Contents/Helpers/Helper.app")

        let names = Set(AppScanner(roots: [box.root]).scan().map(\.name))
        #expect(names == ["Terminalish", "Host"])
    }

    @Test func respectsMaxDepth() throws {
        let box = try Sandbox()
        try box.makeApp("a/b/c/d/Deep.app")
        try box.makeApp("a/Shallow.app")
        let names = AppScanner(roots: [box.root], maxDepth: 2).scan().map(\.name)
        #expect(names == ["Shallow"])
    }

    @Test func picksUpNewlyInstalledAppsOnRescan() throws {
        let box = try Sandbox()
        let scanner = AppScanner(roots: [box.root])
        #expect(scanner.scan().isEmpty)
        try box.makeApp("Fresh.app")
        #expect(scanner.scan().map(\.name) == ["Fresh"])
    }

    @Test func dedupesSameAppAcrossRootsPreferringEarlierRoot() throws {
        let first = try Sandbox()
        let second = try Sandbox()
        let kept = try first.makeApp("Dup.app", info: ["CFBundleIdentifier": "test.dup"])
        try second.makeApp("dup.app", info: ["CFBundleIdentifier": "TEST.DUP"])

        let apps = AppScanner(roots: [first.root, second.root]).scan()
        #expect(apps.count == 1)
        #expect(apps.first?.url.standardizedFileURL == kept.standardizedFileURL)
    }

    @Test func keepsEditionsThatShareABundleID() throws {
        // Xcode.app and Xcode-beta.app are both com.apple.dt.Xcode.
        let box = try Sandbox()
        try box.makeApp("Xcode.app", info: ["CFBundleIdentifier": "com.apple.dt.Xcode"])
        try box.makeApp("Xcode-beta.app", info: ["CFBundleIdentifier": "com.apple.dt.Xcode"])

        let names = AppScanner(roots: [box.root]).scan().map(\.name)
        #expect(names == ["Xcode", "Xcode-beta"])
    }

    @Test func dedupesSymlinkedBundles() throws {
        let box = try Sandbox()
        let real = try box.makeApp("Real.app")
        let other = box.root.appendingPathComponent("Links", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: other.appendingPathComponent("Linked.app"), withDestinationURL: real)

        let apps = AppScanner(roots: [box.root, other]).scan()
        #expect(apps.count == 1)
    }

    @Test func includesHiddenFlaggedBundlesButNotDotFiles() throws {
        // Mirrors /Applications/Safari.app, which carries the UF_HIDDEN flag.
        let box = try Sandbox()
        var hidden = try box.makeApp("Flagged.app")
        var values = URLResourceValues()
        values.isHidden = true
        try hidden.setResourceValues(values)
        #expect(try hidden.resourceValues(forKeys: [.isHiddenKey]).isHidden == true)
        try box.makeApp(".Dotted.app")
        try box.makeApp(".cache/Inside.app")

        let names = AppScanner(roots: [box.root]).scan().map(\.name)
        #expect(names == ["Flagged"])
    }

    @Test func filesAndSymlinksDoNotHideTheirSiblings() throws {
        // Regression: a .DS_Store or symlinked app sorting before real apps in
        // the same folder used to make the scanner skip the rest of the folder.
        let box = try Sandbox()
        let target = try box.makeApp("elsewhere/Target.app")
        let folder = box.root.appendingPathComponent("Suite", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appendingPathComponent(".DS_Store"))
        try Data().write(to: folder.appendingPathComponent("A Readme.txt"))
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("B Link.app"), withDestinationURL: target)
        try box.makeApp("Suite/C Real.app")
        try box.makeApp("Suite/D Real.app")

        let names = Set(AppScanner(roots: [folder]).scan().map(\.name))
        #expect(names == ["B Link", "C Real", "D Real"])
    }

    @Test func skipsBrokenSymlinksAndPlainFilesNamedApp() throws {
        let box = try Sandbox()
        try box.makeApp("Good.app")
        try FileManager.default.createSymbolicLink(
            at: box.root.appendingPathComponent("Dangling.app"),
            withDestinationURL: box.root.appendingPathComponent("gone/Missing.app"))
        try Data("not a bundle".utf8).write(to: box.root.appendingPathComponent("Fake.app"))

        #expect(AppScanner(roots: [box.root]).scan().map(\.name) == ["Good"])
    }

    @Test func recordsInfoPlistModificationDate() throws {
        let box = try Sandbox()
        let url = try box.makeApp("Dated.app")
        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes(
            [.modificationDate: stamp],
            ofItemAtPath: url.appendingPathComponent("Contents/Info.plist").path)

        let app = try #require(AppScanner(roots: [box.root]).scan().first)
        #expect(app.modified == stamp)
    }

    @Test func collectsBundleNamesAsAliases() throws {
        let box = try Sandbox()
        try box.makeApp("Code.app", info: [
            "CFBundleName": "Code",
            "CFBundleDisplayName": "Visual Studio Code",
        ])
        let app = try #require(AppScanner(roots: [box.root]).scan().first)
        #expect(app.name == "Code")
        #expect(app.aliases == ["Visual Studio Code"])
    }

    @Test func missingRootIsHarmless() {
        let scanner = AppScanner(roots: [URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")])
        #expect(scanner.scan().isEmpty)
    }

    @Test func scansRealSystemFoldersQuickly() {
        let clock = ContinuousClock()
        var apps: [AppEntry] = []
        let elapsed = clock.measure { apps = AppScanner().scan() }
        #expect(apps.contains { $0.bundleID == "com.apple.calculator" })
        #expect(apps.contains { $0.bundleID == "com.apple.Safari" })
        #expect(elapsed < .seconds(2))
    }
}
