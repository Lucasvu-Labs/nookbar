import Foundation

/// The kinds of status items the user adds to NookBar (BAR-05, BAR-06, BAR-11, BAR-16): each has an autosave name with a
/// fixed prefix and an accessibility identifier under NookBar's own prefix, by which NookBar finds it, never by process.
public enum OwnItemKind: String, CaseIterable, Sendable {
    case spacer
    case group
    case widget

    /// The fixed start of the item's autosave name (R5).
    public var autosavePrefix: String {
        switch self {
        case .spacer: "NookBarSpacer-"
        case .group: "NookBarGroup-"
        case .widget: "NookBarWidget-"
        }
    }

    /// `NookBarSpacer-<uuid>` and the like, followed by a test copy's `suffix` (finding 19).
    public func autosaveName(_ id: UUID, suffix: String = "") -> String {
        autosavePrefix + id.uuidString + suffix
    }

    /// `com.lucasvu-labs.nookbar.spacer.<uuid>` and the like.
    public func identifier(_ id: UUID) -> String {
        ItemIdentity.ownIdentifierPrefix + rawValue + "." + id.uuidString
    }

    public static func parse(identifier: String) -> (kind: OwnItemKind, id: UUID)? {
        guard identifier.hasPrefix(ItemIdentity.ownIdentifierPrefix) else { return nil }
        let suffix = identifier.dropFirst(ItemIdentity.ownIdentifierPrefix.count)
        guard let dot = suffix.firstIndex(of: "."),
            let kind = OwnItemKind(rawValue: String(suffix[..<dot])),
            let id = UUID(uuidString: String(suffix[suffix.index(after: dot)...]))
        else { return nil }
        return (kind, id)
    }
}

public enum SpacerStyle: String, Codable, CaseIterable, Sendable {
    case blank
    case line
    case dot
}

/// A spacer's widths (BAR-05): continuous integer points 8...80 pt (`SPEC-FURL-2026-11-18-001` R2).
public enum SpacerWidth {
    public static let range: ClosedRange<Double> = 8...80
    public static let presets: [Double] = [8, 16, 24, 32, 48, 64]
    public static let standard = 16.0

    public static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return standard }
        return min(max(value.rounded(), range.lowerBound), range.upperBound)
    }

    /// The preset nearest `value`, the smaller one on a tie; `standard` for a value that is not a number.
    public static func nearest(_ value: Double) -> Double {
        guard value.isFinite else { return standard }
        return presets.min { abs($0 - value) < abs($1 - value) } ?? standard
    }
}

/// A gap of fixed width the user puts between items (BAR-05).
public struct Spacer: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var width: Double
    public var style: SpacerStyle
    public var otherFields: [String: JSONValue]

    public init(
        id: UUID = UUID(), width: Double = SpacerWidth.standard, style: SpacerStyle = .blank,
        otherFields: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.width = SpacerWidth.clamped(width)
        self.style = style
        self.otherFields = otherFields
    }
}

/// An item in a group, and the zone it came from, where it goes back to when it leaves the group (BAR-06).
public struct GroupMember: Equatable, Sendable {
    public var key: ItemKey
    public var previousZone: Zone
    public var otherFields: [String: JSONValue]

    public init(key: ItemKey, previousZone: Zone, otherFields: [String: JSONValue] = [:]) {
        self.key = key
        self.previousZone = previousZone
        self.otherFields = otherFields
    }
}

/// A group of items behind one status item of NookBar's (BAR-06, BAR-07): its members wait in Hidden, and a click on its
/// button opens the secondary bar with them.
public struct ItemGroup: Equatable, Sendable, Identifiable {
    public static let maximumNameLength = 32
    /// What a group button shows above 99 present members.
    public static let manyMembers = "99+"
    public static let standardSymbol = "square.stack"
    public static let symbols: [String] = [
        standardSymbol, "folder", "tray.full", "sparkles", "bubble.left.and.bubble.right", "cloud", "cpu", "shield",
        "music.note", "wrench.and.screwdriver", "terminal", "ellipsis.circle",
    ]

    public var id: UUID
    public var name: String
    public var symbol: String
    public var showsName: Bool
    public var showsBadge: Bool
    public var opensOnHover: Bool
    public var customOrder: Bool
    public var members: [GroupMember]
    public var otherFields: [String: JSONValue]

    public init(
        id: UUID = UUID(), name: String, symbol: String = Self.standardSymbol, showsName: Bool = false,
        showsBadge: Bool = true, opensOnHover: Bool = false, customOrder: Bool = false, members: [GroupMember] = [],
        otherFields: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.name = String(name.prefix(Self.maximumNameLength))
        self.symbol = Self.symbols.contains(symbol) ? symbol : Self.standardSymbol
        self.showsName = showsName
        self.showsBadge = showsBadge
        self.opensOnHover = opensOnHover
        self.customOrder = customOrder
        self.members = members
        self.otherFields = otherFields
    }

    public func buttonTitle(present: Int) -> String {
        let count = showsBadge ? Self.badge(present: present) : ""
        let trimmed = showsName ? name.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if !trimmed.isEmpty, !count.isEmpty {
            return "\(trimmed) \(count)"
        }
        if !trimmed.isEmpty {
            return trimmed
        }
        return count
    }

    public mutating func moveMember(from source: Int, to destination: Int) {
        guard members.indices.contains(source), source != destination else { return }
        let target = min(max(destination, 0), members.count - 1)
        let moved = members.remove(at: source)
        members.insert(moved, at: target)
        customOrder = true
    }

    /// The button's title for `present` members in the menu bar (BAR-07): none for 0, the number up to 99, then 99+.
    public static func badge(present: Int) -> String {
        switch present {
        case ...0: ""
        case 1...99: String(present)
        default: manyMembers
        }
    }
}

/// What a widget does when clicked (BAR-11, R10). Focus Mode came with slice 8 (R11 of SPEC-FURL-2026-11-09-010) and
/// Quick Search with R2 of SPEC-FURL-2026-11-13-004; a widget saved with an action this build does not know opens
/// Settings, and the file keeps what it said.
public enum WidgetAction: Hashable, Sendable {
    case toggleHidden
    case secondaryBar
    case quickSearch
    case focusMode
    case settings
    /// An action of a later build, kept as written.
    case unknown(String)

    /// The actions Settings offers in this build.
    public static let offered: [WidgetAction] = [.toggleHidden, .secondaryBar, .quickSearch, .focusMode, .settings]

    public init(rawValue: String) {
        switch rawValue {
        case "toggle-hidden": self = .toggleHidden
        case "secondary-bar": self = .secondaryBar
        case "quick-search": self = .quickSearch
        case "focus-mode": self = .focusMode
        case "settings": self = .settings
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .toggleHidden: "toggle-hidden"
        case .secondaryBar: "secondary-bar"
        case .quickSearch: "quick-search"
        case .focusMode: "focus-mode"
        case .settings: "settings"
        case .unknown(let raw): raw
        }
    }

    /// What a click runs in this build: an action Settings does not offer opens Settings.
    public var effective: WidgetAction {
        Self.offered.contains(self) ? self : .settings
    }
}

public enum WidgetTemplate: String, CaseIterable, Sendable {
    case toggleHidden
    case secondaryBar
    case quickSearch
    case focusMode
    case settings

    public func makeWidget(id: UUID = UUID()) -> Widget {
        switch self {
        case .toggleHidden: Widget(id: id, symbol: "eye", badge: "", action: .toggleHidden)
        case .secondaryBar: Widget(id: id, symbol: "tray", badge: "", action: .secondaryBar)
        case .quickSearch: Widget(id: id, symbol: "magnifyingglass", badge: "", action: .quickSearch)
        case .focusMode: Widget(id: id, symbol: "bolt", badge: "", action: .focusMode)
        case .settings: Widget(id: id, symbol: "star", badge: "", action: .settings)
        }
    }
}

/// A status item of the user's with an SF Symbol and a short text that runs an action (BAR-11, R10).
public struct Widget: Equatable, Sendable, Identifiable {
    /// The symbols Settings offers; another name in the file is kept and drawn as the first.
    public static let symbols = [
        "star", "bolt", "bell", "flag", "bookmark", "tag", "folder", "tray", "magnifyingglass", "eye",
    ]
    public static let maximumBadgeLength = 12

    public var id: UUID
    public var symbol: String
    public var badge: String
    public var action: WidgetAction
    public var isEnabled: Bool
    public var otherFields: [String: JSONValue]

    public init(
        id: UUID = UUID(), symbol: String = "star", badge: String = "", action: WidgetAction = .secondaryBar,
        isEnabled: Bool = true, otherFields: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.symbol = symbol
        self.badge = String(badge.prefix(Self.maximumBadgeLength))
        self.action = action
        self.isEnabled = isEnabled
        self.otherFields = otherFields
    }

    /// The symbol NookBar draws: the saved one when Settings offers it, else `star`.
    public var drawnSymbol: String {
        Self.symbols.contains(symbol) ? symbol : Self.symbols[0]
    }
}

/// What `layout.json` holds (DATA-01, R5, R6, R10): the user's spacers, groups and widgets. A field this build does not
/// know, at any level, stays in `otherFields` and is written back as it was (DATA-02).
public struct OwnItems: Equatable, Sendable {
    public static let schemaVersion = 1

    public var spacers: [Spacer]
    public var groups: [ItemGroup]
    public var widgets: [Widget]
    public var otherFields: [String: JSONValue]

    public init(
        spacers: [Spacer] = [], groups: [ItemGroup] = [], widgets: [Widget] = [], otherFields: [String: JSONValue] = [:]
    ) {
        self.spacers = spacers
        self.groups = groups
        self.widgets = widgets
        self.otherFields = otherFields
    }

    /// The group `key` belongs to; an item is in one group at most (R6).
    public func group(containing key: ItemKey) -> ItemGroup? {
        groups.first { group in group.members.contains { $0.key == key } }
    }

    /// How many members the groups hold together.
    public var memberCount: Int {
        groups.reduce(0) { $0 + $1.members.count }
    }
}

/// An array in a data file whose elements NookBar reads one by one: an element it cannot read is left out, so that one
/// hand-edited entry never loses the others.
struct Lenient<Element: Decodable>: Decodable {
    var elements: [Element]

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        while !container.isAtEnd {
            if let element = try? container.decode(Element.self) {
                elements.append(element)
            } else if (try? container.decode(JSONValue.self)) == nil {
                break
            }
        }
        self.elements = elements
    }
}

extension Spacer: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, width, style
    }

    /// A spacer without an id is left out; a width that is not a number is 16 (R5.b).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            width: (try? container.decodeIfPresent(Double.self, forKey: .width)) ?? SpacerWidth.standard,
            style: ((try? container.decodeIfPresent(String.self, forKey: .style)) ?? nil).flatMap(SpacerStyle.init)
                ?? .blank,
            otherFields: JSONValue.otherFields(in: decoder, besides: ["id", "width", "style"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(width, forKey: .width)
        try container.encode(style, forKey: .style)
    }
}

extension GroupMember: Codable {
    private enum CodingKeys: String, CodingKey {
        case key, previousZone
    }

    /// A member whose key does not read is left out; a zone that does not read is Visible.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            key: try container.decode(ItemKey.self, forKey: .key),
            previousZone: (try? container.decodeIfPresent(Zone.self, forKey: .previousZone)) ?? .visible,
            otherFields: JSONValue.otherFields(in: decoder, besides: ["key", "previousZone"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        try container.encode(previousZone, forKey: .previousZone)
    }
}

extension ItemGroup: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, name, symbol, showsName, showsBadge, opensOnHover, customOrder, members
    }

    /// A group without an id is left out; its name is cut to 32 characters.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "",
            symbol: ((try? container.decodeIfPresent(String.self, forKey: .symbol)) ?? nil) ?? Self.standardSymbol,
            showsName: ((try? container.decodeIfPresent(Bool.self, forKey: .showsName)) ?? nil) ?? false,
            showsBadge: ((try? container.decodeIfPresent(Bool.self, forKey: .showsBadge)) ?? nil) ?? true,
            opensOnHover: ((try? container.decodeIfPresent(Bool.self, forKey: .opensOnHover)) ?? nil) ?? false,
            customOrder: ((try? container.decodeIfPresent(Bool.self, forKey: .customOrder)) ?? nil) ?? false,
            members: (try? container.decodeIfPresent(Lenient<GroupMember>.self, forKey: .members))?.elements ?? [],
            otherFields: JSONValue.otherFields(
                in: decoder,
                besides: [
                    "id", "name", "symbol", "showsName", "showsBadge", "opensOnHover", "customOrder", "members",
                ]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(showsName, forKey: .showsName)
        try container.encode(showsBadge, forKey: .showsBadge)
        try container.encode(opensOnHover, forKey: .opensOnHover)
        try container.encode(customOrder, forKey: .customOrder)
        try container.encode(members, forKey: .members)
    }
}

extension Widget: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, symbol, badge, action, isEnabled
    }

    /// A widget without an id is left out; a missing symbol is `star`, a missing text empty and a missing action opens
    /// Settings; an unknown symbol or action is kept as written (R10).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            symbol: (try? container.decodeIfPresent(String.self, forKey: .symbol)) ?? Self.symbols[0],
            badge: (try? container.decodeIfPresent(String.self, forKey: .badge)) ?? "",
            action: ((try? container.decodeIfPresent(String.self, forKey: .action)) ?? nil).map(WidgetAction.init)
                ?? .settings,
            isEnabled: ((try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? nil) ?? true,
            otherFields: JSONValue.otherFields(
                in: decoder, besides: ["id", "symbol", "badge", "action", "isEnabled"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(badge, forKey: .badge)
        try container.encode(action.rawValue, forKey: .action)
        try container.encode(isEnabled, forKey: .isEnabled)
    }
}

extension OwnItems: Codable {
    private enum CodingKeys: String, CodingKey {
        case spacers, groups, widgets
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            spacers: (try? container.decodeIfPresent(Lenient<Spacer>.self, forKey: .spacers))?.elements ?? [],
            groups: (try? container.decodeIfPresent(Lenient<ItemGroup>.self, forKey: .groups))?.elements ?? [],
            widgets: (try? container.decodeIfPresent(Lenient<Widget>.self, forKey: .widgets))?.elements ?? [],
            otherFields: JSONValue.otherFields(in: decoder, besides: ["spacers", "groups", "widgets"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(spacers, forKey: .spacers)
        try container.encode(groups, forKey: .groups)
        try container.encode(widgets, forKey: .widgets)
    }
}
