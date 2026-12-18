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
        // `words` holds only letters and digits, so drop punctuation from the
        // query too ("xc-b" -> "xcb" still finds "Xcode-beta").
        // But if stripping leaves a single character ("c+" -> "c"), the fuzzy
        // tier would match nearly every app mid-typing, so skip it.
        let alphanumericQuery = query.filter { $0.isLetter || $0.isNumber }
        let strippedTooMuch = alphanumericQuery.count < query.count && alphanumericQuery.count < 2
        if !alphanumericQuery.isEmpty, !strippedTooMuch,
           let fuzzy = subsequenceScore(query: Array(alphanumericQuery), words: words) {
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

    /// Fuzzy matching only looks at this many leading characters of a name.
    static let maxFuzzyLength = 128

    /// Best in-order alignment of the query across the words, scoring
    /// word-start hits and consecutive runs. Returns nil if the query is not a
    /// subsequence.
    ///
    /// Uses dynamic programming rather than taking the first occurrence of
    /// each letter: greedy matching of "sp" against "Visual Studio Preview"
    /// would take the mid-word "s" in "Visual" and miss the word starts.
    /// Names are short (tens of characters), so O(query × name²) is trivial.
    static func subsequenceScore(query: [Character], words: [String]) -> Int? {
        // Flatten into characters tagged with whether each starts a word.
        var chars: [(ch: Character, wordStart: Bool)] = []
        outer: for word in words {
            for (i, ch) in word.enumerated() {
                // Bound the O(m·n²) work: a hostile Info.plist can declare a
                // name of any length, and this runs on every keystroke.
                if chars.count >= maxFuzzyLength { break outer }
                chars.append((ch, i == 0))
            }
        }
        let n = chars.count, m = query.count
        guard m > 0, m <= n else { return nil }

        func hit(_ j: Int) -> Int { 10 + (chars[j].wordStart ? 30 : 0) }

        // best[j] = best score with the current query character matched at j.
        var best = [Int?](repeating: nil, count: n)
        for j in 0..<n where chars[j].ch == query[0] { best[j] = hit(j) }

        for i in 1..<m {
            var next = [Int?](repeating: nil, count: n)
            for j in i..<n where chars[j].ch == query[i] {
                var bestHere: Int?
                for k in (i - 1)..<j {
                    guard let previous = best[k] else { continue }
                    let link = (k == j - 1) ? 20 : -min(j - k, 10)
                    let candidate = previous + link + hit(j)
                    if bestHere == nil || candidate > bestHere! { bestHere = candidate }
                }
                next[j] = bestHere
            }
            best = next
        }
        return best.compactMap { $0 }.max()
    }
}
