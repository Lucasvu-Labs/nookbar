import Foundation

/// The Settings window's own state: the section it shows and where it stands (SETT-02).
public struct SettingsWindowState: Equatable, Sendable {
    /// The smallest window a remembered frame may restore.
    public static let minimumWidth = 600.0
    public static let minimumHeight = 400.0
    /// No display is this large: a larger remembered frame was edited by hand.
    public static let largestSide = 20_000.0

    /// Whether `frame` may be restored: finite, at least the minimum and below `largestSide`.
    public static func isUsable(_ frame: ScreenRect) -> Bool {
        frame.isFinite && (minimumWidth...largestSide).contains(frame.width)
            && (minimumHeight...largestSide).contains(frame.height)
    }

    public var section: SettingsSection
    public var frame: ScreenRect?
    /// The fields of the window's state this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(section: SettingsSection = .general, frame: ScreenRect? = nil, otherFields: [String: JSONValue] = [:]) {
        self.section = section
        self.frame = frame
        self.otherFields = otherFields
    }
}

/// The menu bar's settings (HIDE-04, HIDE-10, HIDE-26) and the zones the user last chose, which a clean launch
/// collapses back to (HIDE-17).
public struct MenuBarSettings: Equatable, Sendable {
    public var iconStyle: IconStyle
    public var dividerLines: Bool
    public var dividerLinesChosen: Bool?
    /// The gap beside a shown zone's divider (R1 of SPEC-FURL-2026-11-19-002); Blank by default.
    public var dividerGap: DividerGap
    public var autoCollapse: Bool
    /// Seconds, within `AutoCollapse.delays`.
    public var autoCollapseDelay: Int
    /// The zones the user, or auto-collapse, last left shown; never a state NookBar forced shown. Every zone shows until
    /// the user first collapses one: on a first launch NookBar's items sit left of every other item, so nothing would
    /// hide.
    public var zonesAtQuit: ZoneVisibility
    /// The zone a new item goes to (HIDE-07): first in Hidden by default.
    public var newItemZone: Zone
    /// Hidden shows when the pointer rests, clicks or scrolls up in the empty menu bar stretch (HIDE-03,
    /// SPEC-FURL-2026-11-16-005); all on by default.
    public var revealOnHover: Bool
    public var revealOnClick: Bool
    public var revealOnScroll: Bool
    /// The hover delay in milliseconds, within `PointerReveal.delays`.
    public var hoverDelay: Int
    /// NookBar's icon is hidden (HIDE-11, R11 of slice 7) while Show or Hide NookBar's Icon has a working
    /// shortcut.
    public var iconHidden: Bool
    /// Visible items under a display's notch move into Hidden (HIDE-08, R2 of slice 10); off by default.
    public var moveFromNotch: Bool
    /// Hidden stays shown on the display in use while it has room for every Visible and Hidden item (HIDE-05, R1 of
    /// SPEC-FURL-2026-11-20-003); on by default.
    public var showsHiddenWithRoom: Bool
    /// What NookBar remembers of each display (HIDE-09, R3 of slice 10).
    public var displays: DisplayRecords
    /// The fields this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(
        iconStyle: IconStyle = .default, dividerLines: Bool = false, autoCollapse: Bool = true,
        autoCollapseDelay: Int = AutoCollapse.defaultDelay, zonesAtQuit: ZoneVisibility = .allShown,
        newItemZone: Zone = .hidden, revealOnHover: Bool = true, revealOnClick: Bool = true,
        revealOnScroll: Bool = true, hoverDelay: Int = PointerReveal.defaultDelay, iconHidden: Bool = false,
        moveFromNotch: Bool = false, showsHiddenWithRoom: Bool = true, displays: DisplayRecords = DisplayRecords(),
        dividerGap: DividerGap = .default, dividerLinesChosen: Bool? = nil, otherFields: [String: JSONValue] = [:]
    ) {
        self.iconStyle = iconStyle
        self.dividerLines = dividerLines
        self.dividerLinesChosen = dividerLinesChosen ?? (dividerLines ? true : nil)
        self.dividerGap = dividerGap
        self.autoCollapse = autoCollapse
        self.autoCollapseDelay = autoCollapseDelay
        self.zonesAtQuit = zonesAtQuit
        self.newItemZone = newItemZone
        self.revealOnHover = revealOnHover
        self.revealOnClick = revealOnClick
        self.revealOnScroll = revealOnScroll
        self.hoverDelay = PointerReveal.clamped(hoverDelay)
        self.iconHidden = iconHidden
        self.moveFromNotch = moveFromNotch
        self.showsHiddenWithRoom = showsHiddenWithRoom
        self.displays = displays
        self.otherFields = otherFields
    }
}

/// The secondary bar's settings (BAR-02, R2, SPEC-FURL-2026-11-17-006): pictures of items stay off until enabled on
/// Screen Recording grant, and `alwaysShow` lets icon/pointer reveals open Secondary Bar directly instead of expanding
/// the menu bar.
public struct SecondaryBarSettings: Equatable, Sendable {
    /// Whether the bar shows pictures of items, which needs Screen Recording.
    public var itemPictures: Bool
    /// Whether the user explicitly toggled `itemPictures` (`nil` lets NookBar enable pictures when Screen Recording
    /// is granted; explicit choices are persisted).
    public var itemPicturesChosen: Bool?
    /// Whether icon clicks and pointer reveals open Secondary Bar directly instead of expanding the menu bar (R3).
    public var alwaysShow: Bool
    /// The fields this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(
        itemPictures: Bool = false, itemPicturesChosen: Bool? = nil, alwaysShow: Bool = false,
        otherFields: [String: JSONValue] = [:]
    ) {
        self.itemPictures = itemPictures
        self.itemPicturesChosen = itemPicturesChosen
        self.alwaysShow = alwaysShow
        self.otherFields = otherFields
    }
}

/// What NookBar keeps of the profiles in `settings.json` so that a quit or a crash does not lose it (PROF-11, slice 8):
/// the profile to return to once a Focus with NookBar's filter ends, and the mode that is on (Focus Mode or Clean
/// Setup), which pauses saving with `layoutUnsettled`. Reset All Settings keeps it: it is state, not a setting.
public struct ProfileState: Equatable, Sendable {
    public var focusFilterReturn: UUID?
    public var mode: ProfileMode?
    /// The fields this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(focusFilterReturn: UUID? = nil, mode: ProfileMode? = nil, otherFields: [String: JSONValue] = [:]) {
        self.focusFilterReturn = focusFilterReturn
        self.mode = mode
        self.otherFields = otherFields
    }
}

/// What `settings.json` holds (DATA-01, SETT-03). Each later slice adds its settings here with a default, so a file
/// from an earlier version still reads, and a field this build does not know stays in `otherFields`, so a file from a
/// later version keeps it.
public struct NookBarSettings: Equatable, Sendable {
    public static let schemaVersion = 1
    public static let defaults = NookBarSettings()

    public var settingsWindow: SettingsWindowState
    /// Where the welcome window stands (ONB-01). Reset All Settings keeps it (SETT-04).
    public var welcome: WelcomeState
    /// Which permissions NookBar asked for and saw granted (PERM-02). Reset All Settings keeps it (SETT-04).
    public var permissions: PermissionHistory
    public var menuBar: MenuBarSettings
    /// The secondary bar's settings (slice 6).
    public var secondaryBar: SecondaryBarSettings
    /// The global shortcuts (slice 7, SEARCH-05, SEARCH-06; slice 8, SEARCH-09).
    public var shortcuts: ShortcutBindings
    /// The Focus filter's profile to return to and the mode that is on (slice 8). Reset All Settings keeps it.
    public var profiles: ProfileState
    /// The menu bar's style (STYLE-05, STYLE-08, STYLE-10, slice 11): Apple's look until the user picks one. Reset All
    /// Settings resets it, the styles of each display included (R7).
    public var appearance: StyleSettings
    /// The rules' options: Check Icon Changes (RULE-08, slice 14).
    public var rules: RulesSettings
    /// Set after an unclean session, so that no layout is recorded until slice 5 sees the bar match (HIDE-17, HIDE-22).
    /// Reset All Settings keeps it.
    public var layoutUnsettled: Bool
    /// The fields of `settings.json` this build does not know, such as those a newer build added, written back as
    /// they were (DATA-02).
    public var otherFields: [String: JSONValue]

    public init(
        settingsWindow: SettingsWindowState = SettingsWindowState(), welcome: WelcomeState = WelcomeState(),
        permissions: PermissionHistory = PermissionHistory(), menuBar: MenuBarSettings = MenuBarSettings(),
        secondaryBar: SecondaryBarSettings = SecondaryBarSettings(), shortcuts: ShortcutBindings = .defaults,
        profiles: ProfileState = ProfileState(), appearance: StyleSettings = StyleSettings(),
        rules: RulesSettings = RulesSettings(), layoutUnsettled: Bool = false, otherFields: [String: JSONValue] = [:]
    ) {
        self.settingsWindow = settingsWindow
        self.welcome = welcome
        self.permissions = permissions
        self.menuBar = menuBar
        self.secondaryBar = secondaryBar
        self.shortcuts = shortcuts
        self.profiles = profiles
        self.appearance = appearance
        self.rules = rules
        self.layoutUnsettled = layoutUnsettled
        self.otherFields = otherFields
    }
}

extension SettingsWindowState: Codable {
    private enum CodingKeys: String, CodingKey {
        case section, frame
    }

    /// An unknown section reads as General, and a frame `isUsable` refuses as none, so that a hand-edited file never
    /// breaks the window (SETT-03).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let section = (try? container.decodeIfPresent(String.self, forKey: .section)).flatMap {
            SettingsSection(rawValue: $0)
        }
        let frame = try? container.decodeIfPresent(ScreenRect.self, forKey: .frame)
        self.init(
            section: section ?? .general, frame: frame.flatMap { Self.isUsable($0) ? $0 : nil },
            otherFields: JSONValue.otherFields(in: decoder, besides: ["section", "frame"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(section, forKey: .section)
        try container.encodeIfPresent(frame, forKey: .frame)
    }
}

extension MenuBarSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case iconStyle, dividerLines, dividerLinesChosen, autoCollapse, autoCollapseDelay, zonesAtQuit, newItemZone,
            revealOnHover, revealOnClick, revealOnScroll, hoverDelay, iconHidden, moveFromNotch, showsHiddenWithRoom,
            displays, dividerGap
    }

    /// A missing or unreadable value reads as its default, and the delay is kept within `AutoCollapse.delays`, so a
    /// hand-edited 999 reads as 60 and the file is written back (HIDE-04, SETT-03). Legacy files without
    /// `dividerLinesChosen: true` migrate to `dividerLines == false` (`SPEC-FURL-2026-11-24-005` R4).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let style = try? container.decodeIfPresent(IconStyle.self, forKey: .iconStyle)
        let lines = (try? container.decodeIfPresent(Bool.self, forKey: .dividerLines)) ?? nil
        let linesChosen = (try? container.decodeIfPresent(Bool.self, forKey: .dividerLinesChosen)) ?? nil
        let autoCollapse = try? container.decodeIfPresent(Bool.self, forKey: .autoCollapse)
        let delay = try? container.decodeIfPresent(Int.self, forKey: .autoCollapseDelay)
        let zones = try? container.decodeIfPresent(ZoneVisibility.self, forKey: .zonesAtQuit)
        let newItemZone = try? container.decodeIfPresent(Zone.self, forKey: .newItemZone)
        func flag(_ key: CodingKeys, default fallback: Bool = false) -> Bool {
            ((try? container.decodeIfPresent(Bool.self, forKey: key)) ?? nil) ?? fallback
        }
        let hoverDelay = (try? container.decodeIfPresent(Int.self, forKey: .hoverDelay)) ?? nil
        self.init(
            iconStyle: style ?? .default,
            dividerLines: linesChosen == true ? (lines ?? false) : false,
            autoCollapse: autoCollapse ?? true,
            autoCollapseDelay: AutoCollapse.clamped(delay ?? AutoCollapse.defaultDelay),
            zonesAtQuit: zones ?? .allShown,
            newItemZone: newItemZone ?? .hidden,
            revealOnHover: flag(.revealOnHover, default: true),
            revealOnClick: flag(.revealOnClick, default: true),
            revealOnScroll: flag(.revealOnScroll, default: true),
            hoverDelay: hoverDelay ?? PointerReveal.defaultDelay,
            iconHidden: flag(.iconHidden),
            moveFromNotch: flag(.moveFromNotch),
            showsHiddenWithRoom: flag(.showsHiddenWithRoom, default: true),
            displays: ((try? container.decodeIfPresent(DisplayRecords.self, forKey: .displays)) ?? nil)
                ?? DisplayRecords(),
            dividerGap: ((try? container.decodeIfPresent(DividerGap.self, forKey: .dividerGap)) ?? nil) ?? .default,
            dividerLinesChosen: linesChosen,
            otherFields: JSONValue.otherFields(
                in: decoder,
                besides: [
                    "iconStyle", "dividerLines", "dividerLinesChosen", "autoCollapse", "autoCollapseDelay",
                    "zonesAtQuit", "newItemZone", "revealOnHover", "revealOnClick", "revealOnScroll", "hoverDelay",
                    "iconHidden", "moveFromNotch", "showsHiddenWithRoom", "displays", "dividerGap",
                ])
        )
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(iconStyle, forKey: .iconStyle)
        try container.encode(dividerLines, forKey: .dividerLines)
        try container.encodeIfPresent(dividerLinesChosen, forKey: .dividerLinesChosen)
        try container.encode(autoCollapse, forKey: .autoCollapse)
        try container.encode(autoCollapseDelay, forKey: .autoCollapseDelay)
        try container.encode(zonesAtQuit, forKey: .zonesAtQuit)
        try container.encode(newItemZone, forKey: .newItemZone)
        try container.encode(revealOnHover, forKey: .revealOnHover)
        try container.encode(revealOnClick, forKey: .revealOnClick)
        try container.encode(revealOnScroll, forKey: .revealOnScroll)
        try container.encode(hoverDelay, forKey: .hoverDelay)
        try container.encode(iconHidden, forKey: .iconHidden)
        try container.encode(moveFromNotch, forKey: .moveFromNotch)
        try container.encode(showsHiddenWithRoom, forKey: .showsHiddenWithRoom)
        try container.encode(displays, forKey: .displays)
        try container.encode(dividerGap, forKey: .dividerGap)
    }
}

extension SecondaryBarSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case itemPictures, itemPicturesChosen, alwaysShow
    }

    /// A missing or unreadable value reads as off (R2), with `itemPicturesChosen` nil and `alwaysShow` false unless
    /// explicitly saved.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            itemPictures: (try? container.decodeIfPresent(Bool.self, forKey: .itemPictures)) ?? false,
            itemPicturesChosen: (try? container.decodeIfPresent(Bool.self, forKey: .itemPicturesChosen)) ?? nil,
            alwaysShow: (try? container.decodeIfPresent(Bool.self, forKey: .alwaysShow)) ?? false,
            otherFields: JSONValue.otherFields(
                in: decoder, besides: ["itemPictures", "itemPicturesChosen", "alwaysShow"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(itemPictures, forKey: .itemPictures)
        try container.encodeIfPresent(itemPicturesChosen, forKey: .itemPicturesChosen)
        if alwaysShow {
            try container.encode(true, forKey: .alwaysShow)
        }
    }
}

extension ProfileState: Codable {
    private enum CodingKeys: String, CodingKey {
        case focusFilterReturn, mode
    }

    /// An ID or a mode that cannot be read reads as none.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = ((try? container.decodeIfPresent(String.self, forKey: .mode)) ?? nil).flatMap(ProfileMode.init)
        self.init(
            focusFilterReturn: (try? container.decodeIfPresent(UUID.self, forKey: .focusFilterReturn)) ?? nil,
            mode: mode, otherFields: JSONValue.otherFields(in: decoder, besides: ["focusFilterReturn", "mode"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(focusFilterReturn, forKey: .focusFilterReturn)
        try container.encodeIfPresent(mode?.rawValue, forKey: .mode)
    }
}

extension NookBarSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case settingsWindow, welcome, permissions, menuBar, secondaryBar, shortcuts, profiles, appearance, rules,
            layoutUnsettled
    }

    /// A missing or unreadable value reads as its default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let window = try? container.decodeIfPresent(SettingsWindowState.self, forKey: .settingsWindow)
        let welcome = try? container.decodeIfPresent(WelcomeState.self, forKey: .welcome)
        let permissions = try? container.decodeIfPresent(PermissionHistory.self, forKey: .permissions)
        let menuBar = try? container.decodeIfPresent(MenuBarSettings.self, forKey: .menuBar)
        let secondaryBar = try? container.decodeIfPresent(SecondaryBarSettings.self, forKey: .secondaryBar)
        let shortcuts = try? container.decodeIfPresent(ShortcutBindings.self, forKey: .shortcuts)
        let profiles = try? container.decodeIfPresent(ProfileState.self, forKey: .profiles)
        let appearance = try? container.decodeIfPresent(StyleSettings.self, forKey: .appearance)
        let rules = try? container.decodeIfPresent(RulesSettings.self, forKey: .rules)
        let unsettled = try? container.decodeIfPresent(Bool.self, forKey: .layoutUnsettled)
        self.init(
            settingsWindow: window ?? SettingsWindowState(),
            welcome: welcome ?? WelcomeState(),
            permissions: permissions ?? PermissionHistory(),
            menuBar: menuBar ?? MenuBarSettings(),
            secondaryBar: secondaryBar ?? SecondaryBarSettings(),
            shortcuts: shortcuts ?? .defaults,
            profiles: profiles ?? ProfileState(),
            appearance: appearance ?? StyleSettings(),
            rules: rules ?? RulesSettings(),
            layoutUnsettled: unsettled ?? false,
            otherFields: JSONValue.otherFields(
                in: decoder,
                besides: [
                    "settingsWindow", "welcome", "permissions", "menuBar", "secondaryBar", "shortcuts", "profiles",
                    "appearance", "rules", "layoutUnsettled",
                ]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(settingsWindow, forKey: .settingsWindow)
        try container.encode(welcome, forKey: .welcome)
        try container.encode(permissions, forKey: .permissions)
        try container.encode(menuBar, forKey: .menuBar)
        try container.encode(secondaryBar, forKey: .secondaryBar)
        try container.encode(shortcuts, forKey: .shortcuts)
        try container.encode(profiles, forKey: .profiles)
        try container.encode(appearance, forKey: .appearance)
        try container.encode(rules, forKey: .rules)
        try container.encode(layoutUnsettled, forKey: .layoutUnsettled)
    }
}
