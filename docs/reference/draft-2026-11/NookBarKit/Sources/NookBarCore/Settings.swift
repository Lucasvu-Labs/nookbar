import Foundation

/// Modifier keys of a shortcut, with Carbon's bit values.
public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 8)
    public static let shift = KeyModifiers(rawValue: 1 << 9)
    public static let option = KeyModifiers(rawValue: 1 << 11)
    public static let control = KeyModifiers(rawValue: 1 << 12)

    /// "⌃⌥⇧⌘", in the order macOS shows them.
    public var symbols: String {
        (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "") + (contains(.shift) ? "⇧" : "")
            + (contains(.command) ? "⌘" : "")
    }
}

/// A global shortcut. `keyLabel` is how the key looked when it was recorded, for showing it again.
public struct HotKey: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: KeyModifiers
    public var keyLabel: String

    public init(keyCode: UInt32, modifiers: KeyModifiers, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public var displayText: String { modifiers.symbols + keyLabel }

    /// A shortcut needs ⌘, ⌥ or ⌃, so it never swallows plain typing.
    public var isUsable: Bool {
        !modifiers.intersection([.command, .option, .control]).isEmpty
    }

    /// ⌘⇧Space, the spec's default for Quick Search (SEARCH-01).
    public static let quickSearchDefault = HotKey(keyCode: 49, modifiers: [.command, .shift], keyLabel: "Space")
}

/// What a shortcut does (SEARCH-05, SEARCH-06).
public enum HotKeyAction: Codable, Hashable, Sendable {
    case toggleHidden
    case toggleAlwaysHidden
    case secondaryBar
    case quickSearch
    case toggleFurlIcon
    case focusMode
    case clickItem(itemID: String)
    case switchProfile(profileID: UUID)
}

/// The symbol Furl shows for its own item in the menu bar.
public enum MenuBarIconStyle: String, Codable, CaseIterable, Sendable {
    case chevron
    case ellipsis
    case lines
    case sparkles
    case circle

    public var symbolName: String {
        switch self {
        case .chevron: "chevron.left"
        case .ellipsis: "ellipsis"
        case .lines: "line.3.horizontal"
        case .sparkles: "sparkles"
        case .circle: "circle.grid.2x1.fill"
        }
    }
}

public struct HotKeyBinding: Codable, Hashable, Sendable {
    public var action: HotKeyAction
    public var hotKey: HotKey

    public init(action: HotKeyAction, hotKey: HotKey) {
        self.action = action
        self.hotKey = hotKey
    }
}

/// Everything the user sets, saved as one file. Fields missing from an older file get their defaults.
public struct FurlSettings: Codable, Equatable, Sendable {
    public var showsOnClick = true
    public var showsOnHover = false
    public var showsOnScroll = false
    public var hoverDelay: TimeInterval = 0.3
    public var autoCollapses = true
    public var autoCollapseDelay: TimeInterval = 5
    public var keepsAllShownOnWideDisplays = true
    public var usesSecondaryBarWhenCrowded = true
    public var newItemZone: MenuBarZone = .hidden
    public var movesItemsAwayFromNotch = false
    public var showsDividerLines = true
    public var hidesFurlIcon = false
    public var menuBarIcon: MenuBarIconStyle = .chevron
    public var focusAllowedItems: [String] = []
    public var itemSpacing: Int?
    public var selectionPadding: Int?
    public var capturesIconImages = false
    public var checksIconChanges = false
    public var iconCheckInterval: TimeInterval = 30
    public var style = StyleSettings()
    public var hotKeys: [HotKeyBinding] = [HotKeyBinding(action: .quickSearch, hotKey: .quickSearchDefault)]
    public var activeProfileID: UUID?
    /// Furl's own moves (a profile switch, Focus Mode, a rule) have items away from the active profile, or one
    /// stopped part-way. Kept in the file so that after a quit or crash the next launch does not save that layout.
    public var layoutUnsettled = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = FurlSettings()
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? values.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        showsOnClick = read(.showsOnClick, defaults.showsOnClick)
        showsOnHover = read(.showsOnHover, defaults.showsOnHover)
        showsOnScroll = read(.showsOnScroll, defaults.showsOnScroll)
        hoverDelay = clamped(read(.hoverDelay, defaults.hoverDelay), to: 0.1...2, otherwise: defaults.hoverDelay)
        autoCollapses = read(.autoCollapses, defaults.autoCollapses)
        autoCollapseDelay = clamped(
            read(.autoCollapseDelay, defaults.autoCollapseDelay), to: 1...60, otherwise: defaults.autoCollapseDelay)
        keepsAllShownOnWideDisplays = read(.keepsAllShownOnWideDisplays, defaults.keepsAllShownOnWideDisplays)
        usesSecondaryBarWhenCrowded = read(.usesSecondaryBarWhenCrowded, defaults.usesSecondaryBarWhenCrowded)
        newItemZone = read(.newItemZone, defaults.newItemZone)
        movesItemsAwayFromNotch = read(.movesItemsAwayFromNotch, defaults.movesItemsAwayFromNotch)
        showsDividerLines = read(.showsDividerLines, defaults.showsDividerLines)
        hidesFurlIcon = read(.hidesFurlIcon, defaults.hidesFurlIcon)
        menuBarIcon = read(.menuBarIcon, defaults.menuBarIcon)
        focusAllowedItems = read(.focusAllowedItems, defaults.focusAllowedItems)
        itemSpacing = read(.itemSpacing, defaults.itemSpacing)
        selectionPadding = read(.selectionPadding, defaults.selectionPadding)
        capturesIconImages = read(.capturesIconImages, defaults.capturesIconImages)
        checksIconChanges = read(.checksIconChanges, defaults.checksIconChanges)
        iconCheckInterval = clamped(
            read(.iconCheckInterval, defaults.iconCheckInterval), to: 10...600, otherwise: defaults.iconCheckInterval)
        style = read(.style, defaults.style)
        hotKeys = read(.hotKeys, defaults.hotKeys)
        activeProfileID = read(.activeProfileID, defaults.activeProfileID)
        layoutUnsettled = read(.layoutUnsettled, defaults.layoutUnsettled)
    }

    /// The spacing values macOS offers by default, for the reset button (BAR-09).
    public static let systemItemSpacing = 16
    public static let systemSelectionPadding = 8
}
