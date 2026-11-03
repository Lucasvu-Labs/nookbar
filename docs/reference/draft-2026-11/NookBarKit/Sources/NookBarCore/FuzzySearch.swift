import Foundation

/// Fuzzy matching for Quick Search: every character of the query must appear in order. Matches at the start, after
/// a word break or on a capital, and runs of consecutive characters score higher. Case and accents are ignored,
/// so "dich" finds "Dịch" and "wifi" finds "Wi‑Fi".
public enum FuzzySearch {
    /// `nil` when the query is not a subsequence of the text.
    public static func score(_ query: String, in text: String) -> Int? {
        let pattern = Array(fold(query).filter { !$0.isWhitespace })
        guard !pattern.isEmpty else { return 0 }
        let original = Array(text)
        let folded = original.map { fold(String($0)).first ?? $0 }
        guard folded.count == original.count else { return nil }

        var score = 0
        var patternIndex = 0
        var previousMatch: Int?
        var run = 0
        for (index, character) in folded.enumerated() where patternIndex < pattern.count {
            guard character == pattern[patternIndex] else { continue }
            score += 10
            if let previousMatch, previousMatch + 1 == index {
                run += 1
                score += run * 5
            } else {
                run = 0
            }
            if index == 0 || isBoundary(original[index - 1]) { score += 20 }
            if original[index].isUppercase { score += 15 }
            previousMatch = index
            patternIndex += 1
        }
        guard patternIndex == pattern.count else { return nil }
        if String(folded).hasPrefix(String(pattern)) { score += 100 }
        return score
    }

    /// Items whose name matches, best first; ties keep their original order.
    public static func rank<Item>(_ items: [Item], query: String, name: (Item) -> String) -> [Item] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return items }
        return items.enumerated()
            .compactMap { offset, item in score(query, in: name(item)).map { (offset, item, $0) } }
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0 < $1.0 }
            .map(\.1)
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "\u{2011}", with: "-")
    }

    private static func isBoundary(_ character: Character) -> Bool {
        character == " " || character == "-" || character == "_" || character == "." || character == "\u{2011}"
    }
}
