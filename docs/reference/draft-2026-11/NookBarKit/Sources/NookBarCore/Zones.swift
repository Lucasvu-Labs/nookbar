import CoreGraphics
import Foundation

/// Which zones are showing. The menu bar reads, left to right: always-hidden items, the always-hidden divider,
/// hidden items, the hidden divider, the Furl icon, visible items. A divider hides its zone by growing wider than
/// the screen, which pushes everything left of it out of view.
public struct ZoneState: Equatable, Sendable {
    public private(set) var hiddenShown: Bool
    public private(set) var alwaysHiddenShown: Bool

    public init(hiddenShown: Bool, alwaysHiddenShown: Bool) {
        self.hiddenShown = hiddenShown || alwaysHiddenShown
        self.alwaysHiddenShown = alwaysHiddenShown
    }

    public static let collapsed = ZoneState(hiddenShown: false, alwaysHiddenShown: false)
    public static let allShown = ZoneState(hiddenShown: true, alwaysHiddenShown: true)

    public func isShown(_ zone: MenuBarZone) -> Bool {
        switch zone {
        case .visible: true
        case .hidden: hiddenShown
        case .alwaysHidden: alwaysHiddenShown
        }
    }

    /// The always-hidden zone sits left of the hidden divider, so showing it shows the hidden zone too.
    public mutating func show(_ zone: MenuBarZone) {
        switch zone {
        case .visible: break
        case .hidden: hiddenShown = true
        case .alwaysHidden:
            hiddenShown = true
            alwaysHiddenShown = true
        }
    }

    /// Hiding the hidden zone pushes the always-hidden zone out of view as well.
    public mutating func hide(_ zone: MenuBarZone) {
        switch zone {
        case .visible: break
        case .hidden:
            hiddenShown = false
            alwaysHiddenShown = false
        case .alwaysHidden: alwaysHiddenShown = false
        }
    }

    public mutating func toggle(_ zone: MenuBarZone) {
        if isShown(zone) { hide(zone) } else { show(zone) }
    }

    /// Divider lengths for this state.
    public func dividerLengths(widestScreen: CGFloat, showsDividerLine: Bool) -> (
        hidden: CGFloat, alwaysHidden: CGFloat
    ) {
        let shown = DividerLength.shown(showsLine: showsDividerLine)
        let hiddenLength = DividerLength.hidden(widestScreen: widestScreen)
        return (hiddenShown ? shown : hiddenLength, alwaysHiddenShown ? shown : hiddenLength)
    }
}

public enum DividerLength {
    /// A thin divider when its zone shows: a point, or room for the faint line when the user wants to see it.
    public static func shown(showsLine: Bool) -> CGFloat {
        showsLine ? 9 : 1
    }

    /// Long enough to push everything left of it past the left edge of the widest screen.
    public static func hidden(widestScreen: CGFloat) -> CGFloat {
        widestScreen + 500
    }

    /// Length while Furl is not running its zones: every item shows.
    public static let released: CGFloat = 0
}

/// When shown zones close again by themselves.
public struct AutoCollapsePolicy: Equatable, Sendable {
    public enum Decision: Equatable, Sendable {
        case collapse
        /// Ask again after this many seconds: the pointer is in the menu bar or a menu is open.
        case wait(TimeInterval)
    }

    public let delay: TimeInterval
    public static let retry: TimeInterval = 2

    public init(delay: TimeInterval) {
        self.delay = delay
    }

    public func decide(pointerInMenuBar: Bool, menuOpen: Bool) -> Decision {
        pointerInMenuBar || menuOpen ? .wait(Self.retry) : .collapse
    }
}

/// On a very wide display there may be room for everything; then hiding only gets in the way (HIDE-05).
public enum WideDisplayRule {
    public static let threshold: CGFloat = 2560

    public static func keepsAllShown(space: MenuBarSpace, allItemsWidth: CGFloat, enabled: Bool) -> Bool {
        enabled && space.screen.frame.width > threshold && space.fits(width: allItemsWidth)
    }
}

/// Computes which app bundle identifiers belong to concealed zones when using a system status-item conceal adapter.
public enum ConcealedBundlesPlanner {
    public static let allSystemItems: [String] = [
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

    public static func concealedBundleIDs(
        state: ZoneState, arrangement: Arrangement, items: [MenuBarItem], keepsAllShown: Bool,
        controlsOutOfOrder: Bool, mainBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> Set<String> {
        guard !keepsAllShown, !controlsOutOfOrder, !(state.hiddenShown && state.alwaysHiddenShown) else {
            return []
        }
        let hiddenIDs =
            (state.hiddenShown ? [] : arrangement.hidden)
            + (state.alwaysHiddenShown ? [] : arrangement.alwaysHidden)
        guard !hiddenIDs.isEmpty else { return [] }

        let visibleIDs = Set(
            arrangement.visible
                + (state.hiddenShown ? arrangement.hidden : [])
                + (state.alwaysHiddenShown ? arrangement.alwaysHidden : [])
        )
        let byID = Dictionary(items.map { ($0.id, $0.bundleIdentifier) }, uniquingKeysWith: { first, _ in first })
        let visibleBundles = Set(
            visibleIDs.compactMap { id -> String? in
                let bundle = byID[id] ?? String(id.split(separator: "/", maxSplits: 1).first ?? "")
                return bundle.isEmpty ? nil : bundle
            }
        )

        var concealed = Set<String>()
        for id in hiddenIDs {
            let bundle = byID[id] ?? String(id.split(separator: "/", maxSplits: 1).first ?? "")
            guard !bundle.isEmpty, !bundle.lowercased().hasPrefix("com.apple."), !visibleBundles.contains(bundle) else {
                continue
            }
            concealed.insert(bundle)
            if bundle.hasSuffix(".debug") {
                let base = String(bundle.dropLast(".debug".count))
                if !base.isEmpty, !visibleBundles.contains(base) { concealed.insert(base) }
            } else {
                let debugVariant = bundle + ".debug"
                if !visibleBundles.contains(debugVariant) { concealed.insert(debugVariant) }
            }
        }

        let protectedBundles: Set<String> = Set(
            [
                "com.lucasvu-labs.nookbar",
                mainBundleIdentifier,
                "com.apple.controlcenter",
                "com.apple.systemuiserver",
                "com.apple.MenuBarAgent",
                "com.apple.WindowManager",
            ].compactMap { $0 }
        )
        concealed.subtract(protectedBundles)
        return concealed
    }
}
