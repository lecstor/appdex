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

    /// Vendor suites nest deeply, e.g.
    /// `/Applications/Canon Utilities/EOS Utility/EU3/EOS Utility 3.app` is at
    /// level 4, which the original limit of 3 never reached.
    public static let defaultMaxDepth = 5

    public init(roots: [URL] = AppScanner.defaultRoots, maxDepth: Int = AppScanner.defaultMaxDepth) {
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
            // uninstalls), plain files that merely end in `.app`, and links to
            // arbitrary folders (which would show up as an "app" that opens
            // that folder).
            var targetIsDirectory: ObjCBool = false
            if isApp, fm.fileExists(atPath: url.path, isDirectory: &targetIsDirectory),
               targetIsDirectory.boolValue, Self.looksLikeBundle(url) {
                found.append(url)
            }

            if isRealDirectory && (isDotFile || isApp || enumerator.level >= maxDepth) {
                enumerator.skipDescendants()
            }
        }
        return found
    }

    /// macOS bundles have `Contents/`; iOS apps installed on Apple silicon
    /// have a `Wrapper/` + `WrappedBundle` layout instead.
    static func looksLikeBundle(_ url: URL) -> Bool {
        let fm = FileManager.default
        return ["Contents", "WrappedBundle", "Wrapper"].contains {
            fm.fileExists(atPath: url.appendingPathComponent($0).path)
        }
    }

    /// Longest name kept from a bundle. Info.plist strings are unbounded.
    static let maxNameLength = 200

    /// Builds an entry from a bundle on disk. Reads `Info.plist` directly so
    /// that `Bundle`'s process-wide cache never serves stale data.
    static func entry(for url: URL) -> AppEntry? {
        let fileBase = url.deletingPathExtension().lastPathComponent
        let plist = readInfoPlist(for: url)
        let info = plist?.contents

        let bundleID = (info?["CFBundleIdentifier"] as? String).map { String($0.prefix(maxNameLength)) }
        let bundleName = nonEmpty(info?["CFBundleName"])
        let bundleDisplayName = nonEmpty(info?["CFBundleDisplayName"])

        // Deliberately not `FileManager.displayName(atPath:)`: it asks
        // LaunchServices, which can stall indefinitely (observed under
        // concurrent calls), and a stuck scan means a stale app list.
        // Cached until Info.plist changes: reading localization files (Apple's
        // loctables hold every language) is most of a scan's cost.
        var display = NameCache.shared.name(for: url, modified: plist?.modified) {
            finderName(for: url, fileBase: fileBase, info: info) ?? cleanName(fileBase)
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
        for plistURL in candidates where isSafeToRead(plistURL) {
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

    /// The name Finder shows for an app, worked out the way Finder does but
    /// without asking LaunchServices:
    ///
    /// - If the app was renamed (its file name matches neither the declared
    ///   `CFBundleDisplayName` nor `CFBundleName`), Finder shows the file
    ///   name, so return nil. `LSHasLocalizedDisplayName` opts in regardless.
    /// - Otherwise: the localized `CFBundleDisplayName` / `CFBundleName` for
    ///   the user's language (`InfoPlist.strings` or Apple's
    ///   `InfoPlist.loctable`), else the declared `CFBundleDisplayName`.
    ///
    /// Checked against `FileManager.displayName` for every app on a real Mac:
    /// "Find My" (loctable), "DxO PhotoLab 8" (strings), "Yab" for yab.app.
    static func finderName(for url: URL, fileBase: String, info: [String: Any]?) -> String? {
        guard let info else { return nil }
        let declaredDisplay = nonEmpty(info["CFBundleDisplayName"])
        let declaredName = nonEmpty(info["CFBundleName"])
        let notRenamed = [declaredDisplay, declaredName].contains {
            $0?.caseInsensitiveCompare(fileBase) == .orderedSame
        }
        guard notRenamed || isTruthy(info["LSHasLocalizedDisplayName"]) else { return nil }

        // Localized CFBundleName first: Apple apps also localize a short
        // home-screen CFBundleDisplayName ("Playground" for Image Playground)
        // that Finder doesn't show.
        let localized = localizedInfoStrings(for: url)
        return nonEmpty(localized?["CFBundleName"])
            ?? nonEmpty(localized?["CFBundleDisplayName"])
            ?? declaredDisplay
    }

    /// Localized Info.plist keys for the user's preferred language, from
    /// `<lang>.lproj/InfoPlist.strings` or `InfoPlist.loctable`.
    private static func localizedInfoStrings(for url: URL) -> [String: Any]? {
        let resources = url.appendingPathComponent("Contents/Resources", isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: resources.path) else { return nil }

        let lprojs = entries.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(".lproj".count)) }
        if let language = Bundle.preferredLocalizations(from: lprojs).first,
           let strings = readDictionary(resources.appendingPathComponent("\(language).lproj/InfoPlist.strings")),
           strings["CFBundleDisplayName"] != nil || strings["CFBundleName"] != nil {
            return strings
        }

        let loctableURL = resources.appendingPathComponent("InfoPlist.loctable")
        if entries.contains("InfoPlist.loctable"),
           let table = readDictionary(loctableURL, maxBytes: maxLoctableBytes),
           let language = Bundle.preferredLocalizations(from: Array(table.keys)).first {
            return table[language] as? [String: Any]
        }
        return nil
    }

    /// Loctables hold every language in one file, so allow more than Info.plist.
    static let maxLoctableBytes = 8_000_000

    private static func readDictionary(_ url: URL, maxBytes: Int = maxInfoPlistBytes) -> [String: Any]? {
        guard isSafeToRead(url, maxBytes: maxBytes), let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let cleaned = cleanName(string)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Strips invisible formatting characters (WhatsApp's name starts with a
    /// left-to-right mark, U+200E) and bounds the length.
    static func cleanName(_ name: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: name.unicodeScalars.filter { $0.properties.generalCategory != .format })
        return String(String(scalars).trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
    }

    private static func isTruthy(_ value: Any?) -> Bool {
        switch value {
        case let bool as Bool: return bool
        case let number as NSNumber: return number.boolValue
        case let string as String: return ["1", "yes", "true"].contains(string.lowercased())
        default: return false
        }
    }

    /// Display names keyed by bundle path, valid while the bundle's Info.plist
    /// modification date is unchanged (app updates rewrite it). Locked because
    /// scans may run concurrently (tests do). Without a date nothing is cached.
    final class NameCache: @unchecked Sendable {
        static let shared = NameCache()
        private var entries: [String: (modified: Date, language: String?, name: String)] = [:]
        private let lock = NSLock()

        func name(for url: URL, modified: Date?, compute: () -> String) -> String {
            guard let modified else { return compute() }
            // Names are localized, so a language change invalidates them too.
            let language = Locale.preferredLanguages.first
            lock.lock()
            let cached = entries[url.path]
            lock.unlock()
            if let cached, cached.modified == modified, cached.language == language { return cached.name }

            let name = compute()
            lock.lock()
            entries[url.path] = (modified, language, name)
            lock.unlock()
            return name
        }
    }

    /// Largest Info.plist we'll read. Real ones are a few KB.
    static let maxInfoPlistBytes = 1_000_000

    /// Only regular files of a sane size. An Info.plist that is (or links to)
    /// `/dev/zero` or a FIFO would otherwise make `Data(contentsOf:)` allocate
    /// forever or block, and the scan would never finish.
    private static func isSafeToRead(_ url: URL, maxBytes: Int = maxInfoPlistBytes) -> Bool {
        let resolved = url.resolvingSymlinksInPath()
        guard let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true,
              let size = values.fileSize
        else { return false }
        return size <= maxBytes
    }
}
