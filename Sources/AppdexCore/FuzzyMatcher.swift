import Foundation

/// Scores how well a typed query matches an app name. Higher is better;
/// `nil` means no match at all.
///
/// Tiers, best first:
/// 1. exact name
/// 2. name prefix ("saf" -> Safari)
/// 3. prefix of a later word ("code" -> Visual Studio Code)
/// 4. initials ("vsc" -> Visual Studio Code, "tp" -> TablePlus)
/// 5. substring anywhere
/// 6. characters in order (fuzzy), rewarding runs and word starts
public enum FuzzyMatcher {
    public static func score(query rawQuery: String, candidate rawCandidate: String) -> Int? {
        let query = normalize(rawQuery).filter { !$0.isWhitespace }
        guard !query.isEmpty else { return 0 }

        let words = splitWords(rawCandidate)
        let candidate = normalize(rawCandidate)
        let compact = candidate.filter { !$0.isWhitespace }
        let lengthPenalty = min(candidate.count, 60)

        if compact == query { return 10_000 }
        if candidate.hasPrefix(query) || compact.hasPrefix(query) {
            return 9_000 - lengthPenalty
        }
        if let index = words.dropFirst().firstIndex(where: { $0.hasPrefix(query) }) {
            return 8_000 - index * 10 - lengthPenalty
        }
        let initials = String(words.compactMap(\.first))
        if initials.count > 1, initials.hasPrefix(query) {
            return 7_000 + (query.count == initials.count ? 100 : 0) - lengthPenalty
        }
        if compact.contains(query) {
            return 6_000 - lengthPenalty
        }
        if let fuzzy = subsequenceScore(query: Array(query), words: words) {
            return 1_000 + fuzzy - lengthPenalty
        }
        return nil
    }

    /// Lowercases and strips diacritics so "cafe" finds "Café".
    static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }

    /// Splits on spaces/punctuation and on camelCase / letter-digit boundaries.
    /// "TablePlus" -> ["table", "plus"], "Xcode-beta 2" -> ["xcode", "beta", "2"].
    static func splitWords(_ s: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previous: Character?

        func flush() {
            if !current.isEmpty { words.append(normalize(current)) }
            current = ""
        }

        for ch in s {
            if !(ch.isLetter || ch.isNumber) {
                flush()
                previous = nil
                continue
            }
            if let p = previous {
                let camel = p.isLowercase && ch.isUppercase
                let digitEdge = p.isNumber != ch.isNumber
                if camel || digitEdge { flush() }
            }
            current.append(ch)
            previous = ch
        }
        flush()
        return words
    }

    /// Greedy in-order match across the words, scoring word-start hits and
    /// consecutive runs. Returns nil if the query is not a subsequence.
    private static func subsequenceScore(query: [Character], words: [String]) -> Int? {
        // Flatten into characters tagged with whether each starts a word.
        var chars: [(Character, Bool)] = []
        for word in words {
            for (i, ch) in word.enumerated() { chars.append((ch, i == 0)) }
        }

        var score = 0
        var qi = 0
        var lastMatch = -2
        var ci = 0
        while qi < query.count, ci < chars.count {
            if chars[ci].0 == query[qi] {
                score += 10
                if chars[ci].1 { score += 30 }
                if ci == lastMatch + 1 { score += 20 } else if lastMatch >= 0 { score -= min(ci - lastMatch, 10) }
                lastMatch = ci
                qi += 1
            }
            ci += 1
        }
        return qi == query.count ? score : nil
    }
}
