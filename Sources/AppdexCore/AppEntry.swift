import Foundation

/// One launchable application bundle found on disk.
public struct AppEntry: Hashable, Sendable, Identifiable {
    /// Location of the `.app` bundle.
    public let url: URL
    /// Name shown to the user (localized where the system provides one).
    public let name: String
    /// `CFBundleIdentifier`, if the bundle declares one.
    public let bundleID: String?
    /// Other names the app can be found by (file name, `CFBundleName`, ...).
    public let aliases: [String]
    /// Modification date of the bundle's Info.plist, read during the
    /// (background) scan so the UI can detect updated apps without touching
    /// the disk on the main thread.
    public let modified: Date?

    public var id: String { url.path }

    /// Every name the app should match on, display name first.
    public var searchableNames: [String] { [name] + aliases }

    public init(url: URL, name: String, bundleID: String?, aliases: [String] = [], modified: Date? = nil) {
        self.url = url
        self.name = name
        self.bundleID = bundleID
        self.aliases = aliases
        self.modified = modified
    }
}
