import Foundation

public enum AppSearch {
    /// Filters and orders apps for a query.
    ///
    /// An empty query returns every app alphabetically (stable, scannable).
    /// Otherwise apps are ranked by match quality with a bounded bonus for how
    /// often the app has been launched from Appdex, so frequently used apps
    /// win ties without overriding a clearly better name match.
    public static func rank(_ apps: [AppEntry], query: String, usage: [String: Int] = [:]) -> [AppEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return apps }

        let scored: [(AppEntry, Int)] = apps.compactMap { app in
            let best = app.searchableNames
                .enumerated()
                .compactMap { index, name -> Int? in
                    // Prefer hits on the display name over aliases.
                    FuzzyMatcher.score(query: trimmed, candidate: name).map { $0 - (index == 0 ? 0 : 50) }
                }
                .max()
            guard let best else { return nil }
            // Clamp before multiplying: stored counts are user-editable and
            // `launches * 15` would trap on overflow.
            let launches = min(max(usage[app.id] ?? 0, 0), 20)
            return (app, best + launches * 15)
        }

        return scored.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.name.localizedStandardCompare(rhs.0.name) == .orderedAscending
        }.map(\.0)
    }
}
