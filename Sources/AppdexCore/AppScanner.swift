import Foundation

/// Finds application bundles by walking the file system directly.
///
/// This deliberately does not use Spotlight / LaunchServices queries: those
/// depend on the metadata index being current, which is exactly what makes the
/// system launcher miss freshly installed or updated apps.
public struct AppScanner: Sendable {
    public static let defaultRoots: [URL] = {
        var roots = [
            "/Applications",
            "/System/Applications",
            "/System/Library/CoreServices/Applications",
        ].map { URL(fileURLWithPath: $0, isDirectory: true) }
        roots.append(FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true))
        return roots
    }()

    /// Directories to search, in priority order (earlier roots win duplicates).
    public var roots: [URL]
    /// How many folder levels below each root to descend (`.app` bundles are
    /// never descended into).
    public var maxDepth: Int

    public init(roots: [URL] = AppScanner.defaultRoots, maxDepth: Int = 3) {
        self.roots = roots
        self.maxDepth = maxDepth
    }

    public func scan() -> [AppEntry] {
        var seenPaths = Set<String>()
        // Bundle ID + file name: collapses the same app installed in two
        // folders, but keeps side-by-side editions that share an ID
        // (Xcode.app and Xcode-beta.app are both com.apple.dt.Xcode).
        var seenIdentities = Set<String>()
        var results: [AppEntry] = []

        for root in roots {
            for url in appBundles(under: root) {
                let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
                guard seenPaths.insert(resolved).inserted else { continue }
                guard let entry = Self.entry(for: url) else { continue }
                if let id = entry.bundleID {
                    let identity = id.lowercased() + "\u{0}" + url.lastPathComponent.lowercased()
                    guard seenIdentities.insert(identity).inserted else { continue }
                }
                results.append(entry)
            }
        }

        return results.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func appBundles(under root: URL) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            // Not `.skipsHiddenFiles`: that also skips items with the UF_HIDDEN
            // flag, and `/Applications/Safari.app` is a hidden-flagged symlink
            // into the Safari cryptex. Only dot-files are skipped (below).
            options: [.skipsPackageDescendants]
        ) else { return [] }

        var found: [URL] = []
        for case let url as URL in enumerator {
            // `skipDescendants()` must only be called on real directories:
            // called on a file or symlink it skips the item's remaining
            // *siblings* instead, silently dropping apps.
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let isRealDirectory = values?.isDirectory == true && values?.isSymbolicLink != true

            let isDotFile = url.lastPathComponent.hasPrefix(".")
            let isApp = !isDotFile && url.pathExtension.lowercased() == "app"
            // `fileExists` follows symlinks: drops broken links (left behind by
            // uninstalls) and plain files that merely end in `.app`.
            var targetIsDirectory: ObjCBool = false
            if isApp, fm.fileExists(atPath: url.path, isDirectory: &targetIsDirectory),
               targetIsDirectory.boolValue {
                found.append(url)
            }

            if isRealDirectory && (isDotFile || isApp || enumerator.level >= maxDepth) {
                enumerator.skipDescendants()
            }
        }
        return found
    }

    /// Builds an entry from a bundle on disk. Reads `Info.plist` directly so
    /// that `Bundle`'s process-wide cache never serves stale data.
    static func entry(for url: URL) -> AppEntry? {
        let fileBase = url.deletingPathExtension().lastPathComponent
        let plist = readInfoPlist(for: url)
        let info = plist?.contents

        let bundleID = info?["CFBundleIdentifier"] as? String
        let bundleName = info?["CFBundleName"] as? String
        let bundleDisplayName = info?["CFBundleDisplayName"] as? String

        var display = FileManager.default.displayName(atPath: url.path)
        if display.lowercased().hasSuffix(".app") {
            display = String(display.dropLast(4))
        }
        if display.isEmpty { display = fileBase }

        var aliases: [String] = []
        for candidate in [fileBase, bundleDisplayName, bundleName] {
            guard let candidate, !candidate.isEmpty else { continue }
            let isDuplicate = candidate.caseInsensitiveCompare(display) == .orderedSame
                || aliases.contains { $0.caseInsensitiveCompare(candidate) == .orderedSame }
            if !isDuplicate { aliases.append(candidate) }
        }

        return AppEntry(
            url: url, name: display, bundleID: bundleID, aliases: aliases,
            modified: plist?.modified
        )
    }

    /// Returns the bundle's Info.plist and that file's modification date. App
    /// updates rewrite Info.plist (at least the version), so the date is a
    /// cheap signal that the icon may have changed.
    private static func readInfoPlist(for url: URL) -> (contents: [String: Any], modified: Date?)? {
        let candidates = [
            url.appendingPathComponent("Contents/Info.plist"),
            // iOS apps installed on Apple silicon use a wrapper bundle.
            url.appendingPathComponent("WrappedBundle/Info.plist"),
            url.appendingPathComponent("Info.plist"),
        ]
        for plistURL in candidates {
            if let data = try? Data(contentsOf: plistURL),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
               let dict = plist as? [String: Any] {
                let modified = (try? plistURL.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate
                return (dict, modified)
            }
        }
        return nil
    }
}
