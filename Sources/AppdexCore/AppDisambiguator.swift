import Foundation

/// Works out a short location label for apps that share a display name, so
/// two identical "Claude" tiles can read "Applications" and "Chrome Apps".
public enum AppDisambiguator {
    /// Returns a subtitle for every app whose name is shared (case-insensitively)
    /// with another app, keyed by `AppEntry.id`. Apps with unique names get none.
    ///
    /// Prefers the parent folder's display name ("Chrome Apps" for
    /// `Chrome Apps.localized`). If that still collides within the group, e.g.
    /// `/Applications` vs `~/Applications`, falls back to the folder's path
    /// with the home directory abbreviated to `~`.
    ///
    /// - Parameter folderDisplayName: injected for tests; defaults to Finder's
    ///   localized folder name.
    public static func subtitles(
        for apps: [AppEntry],
        homeDirectory: String = NSHomeDirectory(),
        folderDisplayName: (String) -> String = AppDisambiguator.folderName
    ) -> [String: String] {
        let groups = Dictionary(grouping: apps) { $0.name.lowercased() }
        var result: [String: String] = [:]

        for group in groups.values where group.count > 1 {
            let parents = group.map { $0.url.deletingLastPathComponent().path }
            let shortNames = parents.map(folderDisplayName)

            for (index, app) in group.enumerated() {
                let short = shortNames[index]
                let collides = shortNames.enumerated().contains { $0.offset != index && $0.element == short }
                guard collides else {
                    result[app.id] = short
                    continue
                }
                // Same folder name: use the folder path. Same folder too (the
                // localized names match, the files don't): use the file name.
                let sameFolder = parents.enumerated().contains { $0.offset != index && $0.element == parents[index] }
                result[app.id] = sameFolder
                    ? app.url.lastPathComponent
                    : abbreviate(parents[index], home: homeDirectory)
            }
        }
        return result
    }

    /// Finder-style folder name without LaunchServices (which can stall):
    /// the last path component, minus a `.localized` suffix.
    /// "Chrome Apps.localized" -> "Chrome Apps".
    public static func folderName(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.hasSuffix(".localized") ? String(last.dropLast(".localized".count)) : last
    }

    static func abbreviate(_ path: String, home: String) -> String {
        let home = home.hasSuffix("/") ? String(home.dropLast()) : home
        if path == home { return "~" }
        if !home.isEmpty, path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}
