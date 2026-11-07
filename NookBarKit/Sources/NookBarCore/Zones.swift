/// Where an item lives, read from NookBar's icon leftwards: Visible right of the icon, Hidden behind the hidden divider,
/// Always hidden behind the always-hidden divider further left (HIDE-01, HIDE-32).
public enum Zone: String, Codable, CaseIterable, Sendable {
    case visible
    case hidden
    case alwaysHidden = "always-hidden"
}

/// NookBar's own items in the menu bar, from left to right. The bar reads: always-hidden items, the always-hidden
/// divider, hidden items, the hidden divider, NookBar's icon, visible items.
public enum ControlItem: String, CaseIterable, Sendable {
    case alwaysHiddenDivider = "always-hidden-divider"
    case hiddenDivider = "hidden-divider"
    case icon

    /// The accessibility identifier NookBar sets on the item, by which a reading finds it (BAR-16).
    public var identifier: String {
        ItemIdentity.ownIdentifierPrefix + rawValue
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
