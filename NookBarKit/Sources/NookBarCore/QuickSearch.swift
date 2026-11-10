import Foundation

/// One row of Quick Search (SEARCH-04, R4): another app's item with a stable key in the last reading that placed every
/// zone, whose app runs. Its names are for the panel only: never logged or copied (SEARCH-11).
public struct SearchRow: Equatable, Sendable, Identifiable {
    public var key: ItemKey
    /// The title, else the Accessibility description, else the app's name.
    public var name: String
    public var appName: String
    /// The zone the reading placed it in, which a click's lease shows (D5).
    public var zone: Zone
    /// False while the layout is unsettled, when the row shows no zone (R4.c).
    public var showsZone: Bool
    /// The item's width in the reading, for its picture.
    public var width: Double?
    /// The texts a query is matched against: the title, the description and the app's name, those that are not empty.
    public var fields: [String]

    public var id: ItemKey { key }

    public init(
        key: ItemKey, name: String, appName: String, zone: Zone, showsZone: Bool = true, width: Double? = nil,
        fields: [String] = []
    ) {
        self.key = key
        self.name = name
        self.appName = appName
        self.zone = zone
        self.showsZone = showsZone
        self.width = width
        self.fields = fields.isEmpty ? [name] : fields
    }

    /// The item as the secondary bar's click takes it (D5).
    public var member: BarMember {
        BarMember(key: key, appName: appName, zone: zone, width: width)
    }
}

/// Which items Quick Search lists (R4, Q3, Q4): other apps' items with a stable key, in the zones the last reading with
/// every zone shown placed them, whose app runs, left to right. System items, items known only by position and
/// NookBar's own items have no row.
public enum QuickSearchRows {
    /// Whether every item of `reading` is known by a name, as AUTO-07 asks before Shortcuts offers items (R6 of
    /// slice 12): false without a reading, or while one item is known only by its place (ADR-FURL-2026-11-06-001).
    public static func allNamed(in reading: MenuBarReading?) -> Bool {
        guard let reading else { return false }
        return !reading.identities.contains { identity in
            if case .temporary = identity { true } else { false }
        }
    }

    public static func rows(reading: MenuBarReading?, running: Set<String>, layoutUnsettled: Bool) -> [SearchRow] {
        guard let reading else { return [] }
        return BarMembers.placed(in: reading).compactMap { index, zone in
            guard let key = reading.identities[index].stableKey, running.contains(key.bundleIdentifier) else {
                return nil
            }
            let item = reading.items[index]
            let title = cleaned(item.reading.title)
            let description = cleaned(item.reading.description)
            let app = item.appName
            return SearchRow(
                key: key, name: title ?? description ?? app, appName: app, zone: zone, showsZone: !layoutUnsettled,
                width: item.reading.frame.width, fields: [title, description, cleaned(app)].compactMap { $0 })
        }
    }

    private static func cleaned(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

/// Quick Search's fuzzy match (SEARCH-02, R2): every character of the query, without its spaces, in order in one field,
/// ignoring case, diacritics, `đ` and width as `NameMatch` does; consecutive characters, word starts and a field's start
/// score more.
public enum SearchMatch {
    static let matched = 1
    static let consecutive = 5
    static let wordStart = 4
    static let fieldStart = 6
    static let gap = 1

    /// The best score of `query` in any of `fields`; nil when no field holds every character of it in order.
    public static func score(_ query: String, in fields: [String]) -> Int? {
        let wanted = Array(NameMatch.folded(query).filter { !$0.isWhitespace })
        guard !wanted.isEmpty else { return 0 }
        return fields.compactMap { score(wanted, in: Array(NameMatch.folded($0))) }.max()
    }

    /// `rows` that match `query`, best first and in their own order on a tie; every row in its order for an empty query.
    /// The rows that match `query`, in their own order, which is the bar's (SEARCH-07, R3.d of slice 14); all of them
    /// for an empty query.
    public static func filter(_ rows: [SearchRow], query: String) -> [SearchRow] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return rows }
        return rows.filter { score(query, in: $0.fields) != nil }
    }

    public static func rank(_ rows: [SearchRow], query: String) -> [SearchRow] {
        guard NameMatch.folded(query).contains(where: { !$0.isWhitespace }) else { return rows }
        return rows.enumerated()
            .compactMap { index, row in score(query, in: row.fields).map { (index, row, $0) } }
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0 < $1.0 }
            .map(\.1)
    }

    /// The best score of `wanted` as a subsequence of `text`: for each character of `wanted` and each place in `text`
    /// where it can end, the best score so far, carried with a running maximum so that the work stays linear in `text`.
    private static func score(_ wanted: [Character], in text: [Character]) -> Int? {
        guard wanted.count <= text.count else { return nil }
        let none = Int.min / 2
        var previous = [Int](repeating: none, count: text.count)
        for (position, character) in wanted.enumerated() {
            var current = [Int](repeating: none, count: text.count)
            // The best score of the characters before, ending anywhere up to two places back.
            var bestBefore = none
            for index in text.indices {
                if position > 0, index >= 2 {
                    bestBefore = max(bestBefore, previous[index - 2])
                }
                guard text[index] == character else { continue }
                let startsWord = index == 0 || !(text[index - 1].isLetter || text[index - 1].isNumber)
                let own = matched + (startsWord ? wordStart : 0)
                if position == 0 {
                    current[index] = own + (index == 0 ? fieldStart : 0)
                } else {
                    let afterNeighbour = index >= 1 ? previous[index - 1] + consecutive : none
                    let afterGap = bestBefore - gap
                    let best = max(afterNeighbour, afterGap)
                    if best > none / 2 {
                        current[index] = own + best
                    }
                }
            }
            previous = current
        }
        let best = previous.max() ?? none
        return best > none / 2 ? best : nil
    }
}
