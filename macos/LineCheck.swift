// Compares a typed line with the text on the screen, to notice keys that got lost on the way.

enum LineCheck {
    enum Result: Equatable { case same, different, notFound }

    /// Text recognition mixes these up, so they count as the same. Everything else is left out:
    /// spaces and symbols other than / are too small to be read reliably.
    static func key(_ c: Character) -> Character? {
        switch c {
        case "0", "o", "O", "ø", "Ø", "Q", "D": return "o"
        case "1", "l", "I", "i", "і", "|", "!": return "1"
        default:
            // Cyrillic letters that look just like Latin ones.
            if let i = "АВЕКМНОРСТХасеорхукѕјһ".firstIndex(of: c) {
                let latin = Array("ABEKMHOPCTXaceopxyksjh"), n = "АВЕКМНОРСТХасеорхукѕјһ".distance(from: "АВЕКМНОРСТХасеорхукѕјһ".startIndex, to: i)
                return key(latin[n])
            }
            guard c.isLetter || c.isNumber || c == "/" else { return nil }
            return c.lowercased().first
        }
    }

    /// Too short to be told apart from other text on the screen.
    static func canCheck(_ line: String) -> Bool { line.compactMap(key).count >= 4 }

    /// Looks for `line` in the rows on the screen. A long line may wrap over several rows.
    static func compare(_ line: String, with rows: [String]) -> Result {
        let want = line.compactMap(key)
        // A symbol that isn't in the line at all, like § or $, is a misread letter: "?" stands for any one.
        let screen: [Character] = rows.joined().compactMap { c in
            key(c) ?? ("$§€£¢©®¥".contains(c) && !line.contains(c) ? "?" : nil)
        }
        guard !want.isEmpty, !screen.isEmpty else { return .notFound }
        // The same letter twice in a row may be a key that came twice; other extra letters are misread symbols.
        let twice = screen.indices.map { ($0 > 0 && screen[$0 - 1] == screen[$0]) || ($0 + 1 < screen.count && screen[$0 + 1] == screen[$0]) }
        // The number of changes between `want` and the part of the screen that ends at each position.
        var costs = Array(repeating: 0.0, count: screen.count + 1), ends = costs
        for i in 1...want.count {
            ends[0] = Double(i)
            for j in 1...screen.count {
                let seen = screen[j - 1]
                let same = want[i - 1] == seen || seen == "?" || (want[i - 1] == "o" && seen == "e")   // a zero with a stroke looks like e
                ends[j] = min(costs[j - 1] + (same ? 0 : i == 1 ? 1 : 0.6),                                // one letter may be misread
                              costs[j] + 1,                                                              // a key that got lost
                              ends[j - 1] + ("1?".contains(seen) ? 0.1 : twice[j - 1] ? 1 : 0.6))
            }
            swap(&costs, &ends)
        }
        // The line just typed is the lowest one that resembles it; an earlier copy doesn't count.
        guard let last = costs.lastIndex(where: { $0 <= Double(want.count) * 0.35 }) else { return .notFound }
        let best = costs[max(1, last - want.count / 2)...last].min()!
        return best < 1 ? .same : .different
    }
}
