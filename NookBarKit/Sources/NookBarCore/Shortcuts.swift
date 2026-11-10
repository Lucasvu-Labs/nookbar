import Foundation

/// The modifier keys of a shortcut, with the bit values Carbon's `RegisterEventHotKey` takes (SEARCH-05).
public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 8)
    public static let shift = KeyModifiers(rawValue: 1 << 9)
    public static let option = KeyModifiers(rawValue: 1 << 11)
    public static let control = KeyModifiers(rawValue: 1 << 12)

    /// Each modifier with the name `settings.json` gives it and its symbol, in the order macOS shows them: ⌃⌥⇧⌘.
    static let named: [(modifier: KeyModifiers, name: String, symbol: String)] = [
        (.control, "control", "⌃"), (.option, "option", "⌥"), (.shift, "shift", "⇧"), (.command, "command", "⌘"),
    ]

    /// The modifiers of `names`; nil when one of them is not a modifier's name, as in a hand-edited file.
    public init?(names: [String]) {
        var modifiers: KeyModifiers = []
        for name in names {
            guard let found = Self.named.first(where: { $0.name == name }) else { return nil }
            modifiers.insert(found.modifier)
        }
        self = modifiers
    }

    /// The names `settings.json` keeps, in the order macOS shows them.
    public var names: [String] {
        Self.named.filter { contains($0.modifier) }.map(\.name)
    }

    /// The symbols, as ⌃⌥⇧⌘.
    public var symbols: String {
        Self.named.filter { contains($0.modifier) }.map(\.symbol).joined()
    }
}

/// The virtual key codes NookBar names itself (Events.h, `kVK_*`).
public enum KeyCode {
    public static let returnKey: UInt32 = 36
    public static let tab: UInt32 = 48
    public static let space: UInt32 = 49
    public static let delete: UInt32 = 51
    public static let escape: UInt32 = 53
    public static let forwardDelete: UInt32 = 117
}

/// A key and its modifiers, as Carbon registers a hotkey (SEARCH-05): `keyCode` is the keyboard's virtual key code, the
/// same whatever the layout.
public struct KeyCombo: Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: KeyModifiers

    public init(keyCode: UInt32, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// ⌘⇧Space, Quick Search's shortcut until the user changes it (SEARCH-01).
    public static let quickSearchDefault = KeyCombo(keyCode: KeyCode.space, modifiers: [.command, .shift])

    /// The key's name on a US keyboard (Q15): a letter, digit or sign, a symbol for a key without one, "Space", or F1 to
    /// F20; nil for a key NookBar does not name.
    public var keyName: String? {
        Self.keyNames[keyCode]
    }

    /// The shortcut as Settings and Quick Search show it: the modifiers' symbols, then the key's name (or its code).
    public var text: String {
        modifiers.symbols + (keyName ?? "#\(keyCode)")
    }

    private static let keyNames: [UInt32: String] = {
        var names: [UInt32: String] = [:]
        let letters: [(UInt32, String)] = [
            (0, "A"), (1, "S"), (2, "D"), (3, "F"), (4, "H"), (5, "G"), (6, "Z"), (7, "X"), (8, "C"), (9, "V"),
            (11, "B"), (12, "Q"), (13, "W"), (14, "E"), (15, "R"), (16, "Y"), (17, "T"), (31, "O"), (32, "U"),
            (34, "I"), (35, "P"), (37, "L"), (38, "J"), (40, "K"), (45, "N"), (46, "M"),
        ]
        let digits: [(UInt32, String)] = [
            (18, "1"), (19, "2"), (20, "3"), (21, "4"), (22, "6"), (23, "5"), (25, "9"), (26, "7"), (28, "8"),
            (29, "0"),
        ]
        let signs: [(UInt32, String)] = [
            (24, "="), (27, "-"), (30, "]"), (33, "["), (39, "'"), (41, ";"), (42, "\\"), (43, ","), (44, "/"),
            (47, "."), (50, "`"),
        ]
        let keys: [(UInt32, String)] = [
            (KeyCode.returnKey, "↩"), (KeyCode.tab, "⇥"), (KeyCode.space, "Space"), (KeyCode.delete, "⌫"),
            (KeyCode.escape, "⎋"), (KeyCode.forwardDelete, "⌦"), (115, "↖"), (119, "↘"), (116, "⇞"), (121, "⇟"),
            (123, "←"), (124, "→"), (125, "↓"), (126, "↑"),
        ]
        let functionKeys: [UInt32] = [
            122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
        ]
        for (code, name) in letters + digits + signs + keys {
            names[code] = name
        }
        for (index, code) in functionKeys.enumerated() {
            names[code] = "F\(index + 1)"
        }
        return names
    }()
}

/// What a global shortcut does (SEARCH-05, SEARCH-06, SEARCH-09).
public enum ShortcutAction: Hashable, Sendable {
    case toggleHidden
    case toggleAlwaysHidden
    case secondaryBar
    case quickSearch
    case hideIcon
    /// Turns Focus Mode on or off (HIDE-14, slice 8).
    case focusMode
    /// Requests the profile with this ID, as the icon's menu does (SEARCH-09).
    case profile(UUID)
    /// Clicks the item with this stable key, as Quick Search does.
    case item(ItemKey)
    /// Navigate the Menu Bar (SEARCH-07, R3 of slice 14): Quick Search's panel in the bar's order; no default keys.
    case navigate

    /// The seven actions Settings › Shortcuts lists, in its order, which also decides which of two equal shortcuts
    /// keeps its keys (SEARCH-10).
    public static let actions: [ShortcutAction] = [
        .toggleHidden, .toggleAlwaysHidden, .secondaryBar, .quickSearch, .hideIcon, .focusMode, .navigate,
    ]

    /// The action's name in `settings.json` and in the log; any item's shortcut is `item` and any profile's `profile`,
    /// never its key or name (SEARCH-11).
    public var logName: String {
        switch self {
        case .toggleHidden: "toggle-hidden"
        case .toggleAlwaysHidden: "toggle-always-hidden"
        case .secondaryBar: "secondary-bar"
        case .quickSearch: "quick-search"
        case .hideIcon: "hide-icon"
        case .focusMode: "focus-mode"
        case .profile: "profile"
        case .item: "item"
        case .navigate: "navigate"
        }
    }

    /// The key `settings.json` keeps the action's shortcut under; nil for an item's or a profile's, which `items` and
    /// `profiles` keep.
    var fieldName: String? {
        switch self {
        case .toggleHidden: "toggleHidden"
        case .toggleAlwaysHidden: "toggleAlwaysHidden"
        case .secondaryBar: "secondaryBar"
        case .quickSearch: "quickSearch"
        case .hideIcon: "hideIcon"
        case .focusMode: "focusMode"
        case .navigate: "navigate"
        case .profile, .item: nil
        }
    }
}

/// Why a shortcut the user records is refused (SEARCH-05, R5); the old one stays.
public enum ShortcutRefusal: Equatable, Sendable {
    /// Neither ⌘ nor ⌃: Carbon refuses an Option-only shortcut, and one without a modifier would take plain typing.
    case needsCommandOrControl
    /// ⌘ alone with a key, which apps use, or one of `ShortcutRules.reserved`.
    case reserved
    /// Another action has these keys; the recorder names it.
    case taken(ShortcutAction)
}

/// The rules a recorded shortcut must pass (SEARCH-05, R5).
public enum ShortcutRules {
    /// Shortcuts macOS keeps for itself: screenshots, log out, lock, full screen, Force Quit and the input sources and
    /// emoji (§9 of the product spec fixes this list).
    public static let reserved: Set<KeyCombo> = [
        KeyCombo(keyCode: 20, modifiers: [.command, .shift]),
        KeyCombo(keyCode: 21, modifiers: [.command, .shift]),
        KeyCombo(keyCode: 23, modifiers: [.command, .shift]),
        KeyCombo(keyCode: 12, modifiers: [.command, .shift]),
        KeyCombo(keyCode: 12, modifiers: [.control, .command]),
        KeyCombo(keyCode: 3, modifiers: [.control, .command]),
        KeyCombo(keyCode: KeyCode.escape, modifiers: [.option, .command]),
        KeyCombo(keyCode: KeyCode.space, modifiers: [.control]),
        KeyCombo(keyCode: KeyCode.space, modifiers: [.control, .option]),
        KeyCombo(keyCode: KeyCode.space, modifiers: [.control, .command]),
    ]

    /// Why `combo` may not be `action`'s shortcut among `bindings`, or nil.
    public static func refusal(of combo: KeyCombo, for action: ShortcutAction, among bindings: ShortcutBindings)
        -> ShortcutRefusal?
    {
        if let reason = usable(combo) {
            return reason
        }
        if let other = bindings.all.first(where: { $0.combo == combo && $0.action != action }) {
            return .taken(other.action)
        }
        return nil
    }

    /// Why `combo` can be no shortcut at all, whatever else is bound, or nil: also the reason a stored shortcut that
    /// breaks the rules is kept but not registered (R8.e).
    public static func usable(_ combo: KeyCombo) -> ShortcutRefusal? {
        if combo.modifiers.isDisjoint(with: [.command, .control]) {
            return .needsCommandOrControl
        }
        if combo.modifiers == .command || reserved.contains(combo) {
            return .reserved
        }
        return nil
    }
}

/// A profile's shortcut (SEARCH-09), by the profile's ID.
public struct ProfileShortcut: Equatable, Sendable {
    public var id: UUID
    public var combo: KeyCombo

    public init(id: UUID, combo: KeyCombo) {
        self.id = id
        self.combo = combo
    }
}

/// An item's own shortcut (SEARCH-06), by the item's stable key (ADR-FURL-2026-11-06-001).
public struct ItemShortcut: Equatable, Sendable {
    public var key: ItemKey
    public var combo: KeyCombo

    public init(key: ItemKey, combo: KeyCombo) {
        self.key = key
        self.combo = combo
    }
}

/// The global shortcuts `settings.json` keeps (SEARCH-05, SEARCH-06, SEARCH-09): one per action, one per profile by its
/// ID, and one per item by its stable key (ADR-FURL-2026-11-06-001). Only Quick Search has a shortcut by default.
public struct ShortcutBindings: Equatable, Sendable {
    /// The actions' shortcuts; an action without one is missing.
    public var actions: [ShortcutAction: KeyCombo]
    /// The items' shortcuts, in the order they were added.
    public var items: [ItemShortcut]
    /// The profiles' shortcuts, in the order they were added.
    public var profiles: [ProfileShortcut]
    /// The fields this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public static let defaults = ShortcutBindings()

    public init(
        actions: [ShortcutAction: KeyCombo] = [.quickSearch: .quickSearchDefault], items: [ItemShortcut] = [],
        profiles: [ProfileShortcut] = [], otherFields: [String: JSONValue] = [:]
    ) {
        self.actions = actions.filter { $0.key.fieldName != nil }
        self.items = items
        self.profiles = profiles
        self.otherFields = otherFields
    }

    /// Drops the shortcuts of profiles not in `kept`, as when a profile is deleted (SEARCH-09).
    public mutating func removeProfiles(notIn kept: Set<UUID>) {
        profiles.removeAll { !kept.contains($0.id) }
    }

    /// The shortcut of `action`, nil when it has none.
    public func combo(for action: ShortcutAction) -> KeyCombo? {
        switch action {
        case .item(let key): items.first { $0.key == key }?.combo
        case .profile(let id): profiles.first { $0.id == id }?.combo
        default: actions[action]
        }
    }

    /// Sets or, with nil, clears the shortcut of `action`.
    public mutating func set(_ combo: KeyCombo?, for action: ShortcutAction) {
        if case .profile(let id) = action {
            if let index = profiles.firstIndex(where: { $0.id == id }) {
                if let combo {
                    profiles[index].combo = combo
                } else {
                    profiles.remove(at: index)
                }
            } else if let combo {
                profiles.append(ProfileShortcut(id: id, combo: combo))
            }
            return
        }
        guard case .item(let key) = action else {
            actions[action] = combo
            return
        }
        if let index = items.firstIndex(where: { $0.key == key }) {
            if let combo {
                items[index].combo = combo
            } else {
                items.remove(at: index)
            }
        } else if let combo {
            items.append(ItemShortcut(key: key, combo: combo))
        }
    }

    /// Every shortcut in the order that decides which of two equal ones works (SEARCH-10): the six actions in Settings'
    /// order, then the profiles, then the items, each in the order they were added.
    public var all: [(action: ShortcutAction, combo: KeyCombo)] {
        ShortcutAction.actions.compactMap { action in actions[action].map { (action, $0) } }
            + profiles.map { (.profile($0.id), $0.combo) } + items.map { (.item($0.key), $0.combo) }
    }

    /// Each shortcut with the earlier action that has the same keys: that one works and this one does not.
    public var duplicates: [ShortcutAction: ShortcutAction] {
        var first: [KeyCombo: ShortcutAction] = [:]
        var found: [ShortcutAction: ShortcutAction] = [:]
        for (action, combo) in all {
            if let earlier = first[combo] {
                found[action] = earlier
            } else {
                first[combo] = action
            }
        }
        return found
    }
}

extension KeyCombo: Codable {
    private enum CodingKeys: String, CodingKey {
        case keyCode, modifiers
    }

    /// A key code beyond 127 or an unknown modifier makes the shortcut unreadable (SETT-03).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let code = try container.decode(Int.self, forKey: .keyCode)
        let names = try container.decode([String].self, forKey: .modifiers)
        guard (0...127).contains(code), let modifiers = KeyModifiers(names: names) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "not a shortcut"))
        }
        self.init(keyCode: UInt32(code), modifiers: modifiers)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Int(keyCode), forKey: .keyCode)
        try container.encode(modifiers.names, forKey: .modifiers)
    }
}

extension ShortcutBindings: Codable {
    private struct Field: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            nil
        }
    }

    /// One entry of `items`; one that cannot be read is nil, so that it alone is dropped.
    private struct Entry: Decodable {
        var shortcut: ItemShortcut?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Field.self)
            guard let key = try? container.decode(ItemKey.self, forKey: Field(stringValue: "key")),
                let combo = try? KeyCombo(from: decoder)
            else {
                shortcut = nil
                return
            }
            shortcut = ItemShortcut(key: key, combo: combo)
        }
    }

    /// One entry of `profiles`; one that cannot be read is nil, so that it alone is dropped.
    private struct ProfileEntry: Decodable {
        var shortcut: ProfileShortcut?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Field.self)
            guard let id = try? container.decode(UUID.self, forKey: Field(stringValue: "profile")),
                let combo = try? KeyCombo(from: decoder)
            else {
                shortcut = nil
                return
            }
            shortcut = ProfileShortcut(id: id, combo: combo)
        }
    }

    /// An action's field that is missing or unreadable gives its default; `null` is a shortcut the user cleared. An
    /// item's or a profile's entry that cannot be read is dropped.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Field.self)
        var actions: [ShortcutAction: KeyCombo] = [:]
        for action in ShortcutAction.actions {
            guard let name = action.fieldName else { continue }
            let field = Field(stringValue: name)
            if container.contains(field) {
                if (try? container.decodeNil(forKey: field)) == true {
                    continue
                }
                if let combo = try? container.decode(KeyCombo.self, forKey: field) {
                    actions[action] = combo
                    continue
                }
            }
            if let fallback = ShortcutBindings.defaults.actions[action] {
                actions[action] = fallback
            }
        }
        var items: [ItemShortcut] = []
        let entries = (try? container.decode([Entry].self, forKey: Field(stringValue: "items"))) ?? []
        for case let shortcut? in entries.map(\.shortcut) where !items.contains(where: { $0.key == shortcut.key }) {
            items.append(shortcut)
        }
        var profiles: [ProfileShortcut] = []
        let profileEntries =
            (try? container.decode([ProfileEntry].self, forKey: Field(stringValue: "profiles"))) ?? []
        for case let shortcut? in profileEntries.map(\.shortcut)
        where !profiles.contains(where: { $0.id == shortcut.id }) {
            profiles.append(shortcut)
        }
        let known = Set(ShortcutAction.actions.compactMap(\.fieldName) + ["items", "profiles"])
        self.init(
            actions: actions, items: items, profiles: profiles,
            otherFields: JSONValue.otherFields(in: decoder, besides: known))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: Field.self)
        for action in ShortcutAction.actions {
            guard let name = action.fieldName else { continue }
            if let combo = actions[action] {
                try container.encode(combo, forKey: Field(stringValue: name))
            } else {
                try container.encodeNil(forKey: Field(stringValue: name))
            }
        }
        var list = container.nestedUnkeyedContainer(forKey: Field(stringValue: "items"))
        for item in items {
            var entry = list.nestedContainer(keyedBy: Field.self)
            try entry.encode(item.key, forKey: Field(stringValue: "key"))
            try entry.encode(Int(item.combo.keyCode), forKey: Field(stringValue: "keyCode"))
            try entry.encode(item.combo.modifiers.names, forKey: Field(stringValue: "modifiers"))
        }
        var profileList = container.nestedUnkeyedContainer(forKey: Field(stringValue: "profiles"))
        for profile in profiles {
            var entry = profileList.nestedContainer(keyedBy: Field.self)
            try entry.encode(profile.id, forKey: Field(stringValue: "profile"))
            try entry.encode(Int(profile.combo.keyCode), forKey: Field(stringValue: "keyCode"))
            try entry.encode(profile.combo.modifiers.names, forKey: Field(stringValue: "modifiers"))
        }
    }
}

/// Whether a shortcut works (SEARCH-10, R8).
public enum ShortcutStatus: Equatable, Sendable {
    case registered
    /// Registered, but an enabled macOS shortcut has the same keys and may take precedence.
    case sharedWithMacOS
    /// Not registered: an action before it has the same keys.
    case duplicate(of: ShortcutAction)
    /// Not registered: macOS refused it with this status, such as `eventHotKeyExistsErr` (-9878).
    case refused(Int32)
    /// Not registered: a hand-edited `settings.json` holds keys the recorder would refuse (R8.e).
    case notAllowed(ShortcutRefusal)

    /// Whether the shortcut fires.
    public var works: Bool {
        switch self {
        case .registered, .sharedWithMacOS: true
        case .duplicate, .refused, .notAllowed: false
        }
    }

    /// The status in words for the log: a case name and a status code only.
    public var logName: String {
        switch self {
        case .registered: "registered"
        case .sharedWithMacOS: "shared-with-macos"
        case .duplicate: "duplicate"
        case .refused(let status): "refused \(status)"
        case .notAllowed(.needsCommandOrControl): "needs-command-or-control"
        case .notAllowed: "reserved"
        }
    }
}

/// Copy Diagnostics' line for the shortcuts and the pointer (R9.c of slices 7 and 8): counts and case names only.
public struct ShortcutDiagnostics: Equatable, Sendable {
    public var actionsBound: Int
    public var itemShortcuts: Int
    public var profileShortcuts: Int
    public var notRegistered: Int
    public var hover: Bool
    public var click: Bool
    public var scroll: Bool
    public var iconHidden: Bool

    public init(
        actionsBound: Int, itemShortcuts: Int, profileShortcuts: Int = 0, notRegistered: Int, hover: Bool,
        click: Bool, scroll: Bool, iconHidden: Bool
    ) {
        self.actionsBound = actionsBound
        self.itemShortcuts = itemShortcuts
        self.profileShortcuts = profileShortcuts
        self.notRegistered = notRegistered
        self.hover = hover
        self.click = click
        self.scroll = scroll
        self.iconHidden = iconHidden
    }

    public var line: String {
        func onOff(_ value: Bool) -> String { value ? "on" : "off" }
        return "Shortcuts: \(actionsBound) of \(ShortcutAction.actions.count) actions bound, \(itemShortcuts) item "
            + "shortcuts, \(profileShortcuts) profile shortcuts, \(notRegistered) not registered; reveal: hover "
            + "\(onOff(hover)), click \(onOff(click)), scroll \(onOff(scroll)); icon \(iconHidden ? "hidden" : "shown")"
    }
}
