/// Where an item lives, read from NookBar's icon leftwards: Visible right of the icon, Hidden behind the hidden divider,
/// Always hidden behind the always-hidden divider further left (HIDE-01, HIDE-32).
public enum Zone: String, Codable, CaseIterable, Sendable {
    case visible
    case hidden
    case alwaysHidden = "always-hidden"
}

/// NookBar's own items in the menu bar, from left to right. The bar reads: always-hidden items, the always-hidden
/// divider and its extension, hidden items, the hidden divider, its filler and its extension, NookBar's icon, visible
/// items. An extension shows only while its zone is collapsed: it and its divider are both long then, so the divider no
/// longer fits and takes everything on its left out of view with it (HIDE-31, ADR-FURL-2026-11-25-002). The Hidden
/// zone's filler sits between that zone's divider and extension and adds the length that keeps MenuBarAgent's « away
/// (SPEC-FURL-2026-11-24-004): NookBar hides without it whenever it is not in place.
public enum ControlItem: String, CaseIterable, Sendable {
    case alwaysHiddenDivider = "always-hidden-divider"
    case alwaysHiddenExtension = "always-hidden-extension"
    case hiddenDivider = "hidden-divider"
    case hiddenFiller = "hidden-filler"
    case hiddenExtension = "hidden-extension"
    case icon

    /// Right to left: the order NookBar creates its items in, each once AppKit has placed the one before, so that each
    /// new item lands left of the one before (R1): the filler after the hidden extension and before the hidden divider.
    public static let creationOrder: [ControlItem] = [
        .icon, .hiddenExtension, .hiddenFiller, .hiddenDivider, .alwaysHiddenExtension, .alwaysHiddenDivider,
    ]

    /// The items NookBar cannot hide without: every one but a filler (R4 of SPEC-FURL-2026-11-24-004).
    public static let required: [ControlItem] = allCases.filter { !$0.isFiller }

    /// The five zone control items whose outer margins `StatusItemMarginTrimmer` manages (`icon` excluded).
    public static let zoneControls: Set<ControlItem> = Set(allCases.filter { $0 != .icon })

    /// The accessibility identifier NookBar sets on the item, by which a reading finds it (BAR-16).
    public var identifier: String {
        ItemIdentity.ownIdentifierPrefix + rawValue
    }

    /// The zone a divider or an extension closes; nil for the icon.
    public var zone: Zone? {
        switch self {
        case .alwaysHiddenDivider, .alwaysHiddenExtension: .alwaysHidden
        case .hiddenDivider, .hiddenFiller, .hiddenExtension: .hidden
        case .icon: nil
        }
    }

    /// Whether the item is an extension, which shows only while its zone is collapsed.
    public var isExtension: Bool {
        self == .alwaysHiddenExtension || self == .hiddenExtension
    }

    /// Whether the item is a filler: length NookBar adds between a collapsed zone's divider and extension.
    public var isFiller: Bool {
        self == .hiddenFiller
    }

    /// The filler between `zone`'s divider and extension: Hidden's, nil for the other zones.
    public static func filler(of zone: Zone) -> ControlItem? {
        zone == .hidden ? .hiddenFiller : nil
    }

    /// The divider that closes `zone`, nil for Visible.
    public static func divider(of zone: Zone) -> ControlItem? {
        switch zone {
        case .visible: nil
        case .hidden: .hiddenDivider
        case .alwaysHidden: .alwaysHiddenDivider
        }
    }

    /// The extension that sits right of `zone`'s divider, nil for Visible.
    public static func extensionItem(of zone: Zone) -> ControlItem? {
        switch zone {
        case .visible: nil
        case .hidden: .hiddenExtension
        case .alwaysHidden: .alwaysHiddenExtension
        }
    }

    /// The control an identity of NookBar's own names, if any: spacers, groups and widgets are NookBar's too.
    public init?(_ identity: ItemIdentity) {
        guard case .own(let identifier) = identity,
            let control = ControlItem.allCases.first(where: { $0.identifier == identifier })
        else { return nil }
        self = control
    }
}

/// Which zones show (HIDE-02). The always-hidden zone sits left of the hidden one, so showing it shows the hidden zone
/// too, and hiding the hidden zone hides the always-hidden one as well.
public struct ZoneVisibility: Equatable, Sendable {
    public private(set) var hiddenShown: Bool
    public private(set) var alwaysHiddenShown: Bool

    public static let allShown = ZoneVisibility(hiddenShown: true, alwaysHiddenShown: true)
    public static let collapsed = ZoneVisibility(hiddenShown: false, alwaysHiddenShown: false)
    /// Every launch starts with every zone shown, so that nothing is out of view before NookBar knows the bar (HIDE-17).
    public static let atLaunch = allShown

    private init(hiddenShown: Bool, alwaysHiddenShown: Bool) {
        self.hiddenShown = hiddenShown
        self.alwaysHiddenShown = alwaysHiddenShown
    }

    public func isShown(_ zone: Zone) -> Bool {
        switch zone {
        case .visible: true
        case .hidden: hiddenShown
        case .alwaysHidden: alwaysHiddenShown
        }
    }

    public mutating func show(_ zone: Zone) {
        switch zone {
        case .visible: break
        case .hidden: hiddenShown = true
        case .alwaysHidden: (hiddenShown, alwaysHiddenShown) = (true, true)
        }
    }

    public mutating func hide(_ zone: Zone) {
        switch zone {
        case .visible: break
        case .hidden: (hiddenShown, alwaysHiddenShown) = (false, false)
        case .alwaysHidden: alwaysHiddenShown = false
        }
    }

    public mutating func toggle(_ zone: Zone) {
        if isShown(zone) {
            hide(zone)
        } else {
            show(zone)
        }
    }
}

extension ZoneVisibility: Codable {
    private enum CodingKeys: String, CodingKey {
        case hidden, alwaysHidden
    }

    /// Missing values read as collapsed, and Always hidden shown reads with Hidden shown, since it sits behind Hidden.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hidden = (try? container.decodeIfPresent(Bool.self, forKey: .hidden)) ?? false
        let alwaysHidden = (try? container.decodeIfPresent(Bool.self, forKey: .alwaysHidden)) ?? false
        self.init(hiddenShown: hidden || alwaysHidden, alwaysHiddenShown: alwaysHidden)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(hiddenShown, forKey: .hidden)
        try container.encode(alwaysHiddenShown, forKey: .alwaysHidden)
    }
}

#if DEBUG
    /// Allowed system-item keys for the Debug-only `G6-activate` concealer probe (`MenuBarClientCore`).
    /// `MBSystemItemIdentifier` bridges from Objective-C as raw integer enum cases `0...8`.
    public enum SystemMenuBarItems {
        public static let menuBarAgentBundle = "com.apple.MenuBarAgent"
        public static let systemOwners: Set<String> = ["com.apple.controlcenter", "com.apple.systemuiserver"]
        public static let menuBarAgentItems = [
            "battery",
            "bluetooth",
            "clock",
            "displays",
            "keyboard",
            "volume",
            "wifi",
            "screenMirroring",
            "primaryBentoBox",
        ]

        /// System-hosted bundles whose status items live under `com.apple.MenuBarAgent` in Accessibility.
        public static let menuBarAgentHostedBundles = [
            "com.apple.ClockAngel",
            "com.apple.InCallService",
            "com.apple.MediaRemoteUIService",
            "com.apple.ScreenContinuity",
            "com.apple.Sharing.AirDropUI",
            "com.apple.Siri",
            "com.apple.Spotlight",
            "com.apple.menuextra.TimeMachine",
            "com.apple.menuextra.vpn",
            "com.apple.musicrecognition.mac",
            "com.apple.printcenter",
            "com.apple.screencaptureui",
            "com.apple.weather.menu",
        ]

        /// Deduplicated, sorted system item names for diagnostics and human-readable probe logs.
        public static func allowed(from items: [(bundleID: String, identifier: String?)]) -> [String] {
            var allowed = Set(
                items
                    .filter { systemOwners.contains($0.bundleID) }
                    .compactMap(\.identifier)
                    .filter { !$0.isEmpty }
            )
            if items.contains(where: { $0.bundleID == menuBarAgentBundle }) {
                allowed.formUnion(menuBarAgentItems)
            }
            return allowed.sorted()
        }

        /// Raw `MBSystemItemIdentifier` enum integers (`0...8`) expected by `MBAssessmentModeConfiguration`.
        public static func allowedRawValues(from items: [(bundleID: String, identifier: String?)]) -> [Int] {
            guard items.contains(where: { $0.bundleID == menuBarAgentBundle }) else { return [] }
            return Array(menuBarAgentItems.indices)
        }

        /// Extra Apple bundle identifiers hosted under `com.apple.MenuBarAgent` that may not appear in running apps.
        public static func allowedBundles(from items: [(bundleID: String, identifier: String?)]) -> [String] {
            guard items.contains(where: { $0.bundleID == menuBarAgentBundle }) else { return [] }
            return menuBarAgentHostedBundles
        }
    }
#endif
