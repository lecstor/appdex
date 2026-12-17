import Foundation

/// Persists how many times each app has been launched from Appdex.
/// `@unchecked Sendable`: its only state is `UserDefaults`, which is thread-safe.
public final class UsageStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "launchCounts") {
        self.defaults = defaults
        self.key = key
    }

    /// Launch counts keyed by `AppEntry.id` (the bundle path).
    public var counts: [String: Int] {
        defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    public func recordLaunch(of app: AppEntry) {
        var current = counts
        current[app.id, default: 0] += 1
        defaults.set(current, forKey: key)
    }
}
