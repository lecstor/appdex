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
    /// Reads entry by entry: one malformed value (a string, say) is skipped
    /// rather than making the whole dictionary unreadable, which would then be
    /// overwritten (and the history lost) on the next launch.
    public var counts: [String: Int] {
        guard let raw = defaults.dictionary(forKey: key) else { return [:] }
        return raw.compactMapValues { value -> Int? in
            guard let number = value as? NSNumber else { return nil }
            let double = number.doubleValue
            guard double.isFinite else { return nil }
            return Int(exactly: double.rounded()) ?? (double > 0 ? Int.max : nil)
        }
    }

    public func recordLaunch(of app: AppEntry) {
        var current = counts
        let previous = max(current[app.id] ?? 0, 0)
        current[app.id] = previous == Int.max ? previous : previous + 1  // saturate, never trap
        defaults.set(current, forKey: key)
    }
}
