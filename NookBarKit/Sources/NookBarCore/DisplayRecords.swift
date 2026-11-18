import Foundation

/// A display as NookBar keys it (HIDE-09, R3): the UUID macOS gives it, in upper case, which comes back when the
/// display is plugged in again. Never logged or copied (DIAG-03).
public struct DisplayKey: Hashable, Sendable {
    public static let unset = DisplayKey(uncheckedUUID: "00000000-0000-0000-0000-000000000000")

    public let uuid: String

    private init(uncheckedUUID: String) {
        self.uuid = uncheckedUUID
    }

    /// Nil when `uuid` is not a UUID.
    public init?(uuid: String) {
        guard let parsed = UUID(uuidString: uuid) else { return nil }
        self.uuid = parsed.uuidString
    }
}

extension DisplayKey: Codable {
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let key = DisplayKey(uuid: text) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "not a display UUID"))
        }
        self = key
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(uuid)
    }
}

/// What auto-collapse does after a zone opened from one display (HIDE-09, R3, R4): what every display does, or the
/// display's own choice.
public enum AutoCollapseChoice: String, CaseIterable, Sendable {
    case sameAsAll = "same-as-all"
    case on
    case off
}

/// What NookBar remembers of one display (HIDE-09, R3): the zones the user left while it triggered their changes, and
/// its auto-collapse choice.
public struct DisplayRecord: Equatable, Sendable {
    public var display: DisplayKey
    /// Nil until a change of the zones came from this display.
    public var zones: ZoneVisibility?
    public var autoCollapse: AutoCollapseChoice
    /// The fields this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(
        display: DisplayKey, zones: ZoneVisibility? = nil, autoCollapse: AutoCollapseChoice = .sameAsAll,
        otherFields: [String: JSONValue] = [:]
    ) {
        self.display = display
        self.zones = zones
        self.autoCollapse = autoCollapse
        self.otherFields = otherFields
    }
}

/// The displays' records, the most recently used first, at most `most` (HIDE-09, R3).
public struct DisplayRecords: Equatable, Sendable {
    public static let most = 16

    public private(set) var records: [DisplayRecord]

    /// `records`, the first record of each display, the first `most` of them.
    public init(_ records: [DisplayRecord] = []) {
        var seen: Set<DisplayKey> = []
        self.records = Array(records.filter { seen.insert($0.display).inserted }.prefix(Self.most))
    }

    public var count: Int { records.count }

    /// `display`'s record, nil without one.
    public func record(for display: DisplayKey?) -> DisplayRecord? {
        guard let display else { return nil }
        return records.first { $0.display == display }
    }

    /// The zones the user left while `display` triggered their change, which moves its record to the front.
    public mutating func setZones(_ zones: ZoneVisibility, for display: DisplayKey) {
        update(display) { $0.zones = zones }
    }

    /// `display`'s auto-collapse choice, which moves its record to the front.
    public mutating func setAutoCollapse(_ choice: AutoCollapseChoice, for display: DisplayKey) {
        update(display) { $0.autoCollapse = choice }
    }

    /// Moves `display`'s record to the front unchanged, as when it shows NookBar's icon after a display change; nothing
    /// without a record.
    public mutating func use(_ display: DisplayKey) {
        guard record(for: display) != nil else { return }
        update(display) { _ in }
    }

    /// The zones to restore for `display`: its record's, else `fallback`.
    public func zones(for display: DisplayKey?, fallback: ZoneVisibility) -> ZoneVisibility {
        record(for: display)?.zones ?? fallback
    }

    /// `display`'s auto-collapse choice: Same as all displays without a record.
    public func autoCollapseChoice(for display: DisplayKey?) -> AutoCollapseChoice {
        record(for: display)?.autoCollapse ?? .sameAsAll
    }

    /// Whether a zone opened from `display` collapses on its own: its own choice, else `shared`.
    public func autoCollapses(for display: DisplayKey?, shared: Bool) -> Bool {
        switch autoCollapseChoice(for: display) {
        case .sameAsAll: shared
        case .on: true
        case .off: false
        }
    }

    /// Changes `display`'s record, made when it has none, and puts it first; the least recently used goes past `most`.
    private mutating func update(_ display: DisplayKey, _ change: (inout DisplayRecord) -> Void) {
        var record = self.record(for: display) ?? DisplayRecord(display: display)
        change(&record)
        records.removeAll { $0.display == display }
        records.insert(record, at: 0)
        if records.count > Self.most {
            records.removeLast(records.count - Self.most)
        }
    }
}

extension DisplayRecord: Codable {
    private enum CodingKeys: String, CodingKey {
        case display, zones, autoCollapse
    }

    /// A record without a readable UUID is left out; an unknown choice reads as Same as all displays (R3.b).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let choice = ((try? container.decodeIfPresent(String.self, forKey: .autoCollapse)) ?? nil).flatMap(
            AutoCollapseChoice.init(rawValue:))
        self.init(
            display: try container.decode(DisplayKey.self, forKey: .display),
            zones: (try? container.decodeIfPresent(ZoneVisibility.self, forKey: .zones)) ?? nil,
            autoCollapse: choice ?? .sameAsAll,
            otherFields: JSONValue.otherFields(in: decoder, besides: ["display", "zones", "autoCollapse"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(display, forKey: .display)
        try container.encodeIfPresent(zones, forKey: .zones)
        try container.encode(autoCollapse.rawValue, forKey: .autoCollapse)
    }
}

extension DisplayRecords: Codable {
    /// Records read one by one: one that cannot be read is left out, so that one hand-edited entry never loses the
    /// others.
    public init(from decoder: any Decoder) throws {
        self.init(try Lenient<DisplayRecord>(from: decoder).elements)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(records)
    }
}

/// Where a display stands among the displays, for the log (R7): its place, the main display first, and how many there
/// are; never its UUID or name.
public struct DisplayPosition: Equatable, Sendable {
    public var index: Int
    public var count: Int

    public init(index: Int, count: Int) {
        self.index = index
        self.count = count
    }

    /// `key`'s place among `displays`, nil when it is unknown or not among them.
    public static func of(_ key: DisplayKey?, in displays: [DisplayMetrics]) -> DisplayPosition? {
        guard let key, let index = displays.firstIndex(where: { $0.key == key }) else { return nil }
        return DisplayPosition(index: index + 1, count: displays.count)
    }

    /// `display <index> of <count>`.
    public var text: String {
        "display \(index) of \(count)"
    }
}
