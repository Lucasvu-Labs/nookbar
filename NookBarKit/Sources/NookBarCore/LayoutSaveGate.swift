import Foundation

/// What decides when the set of items in the menu bar changed: two readings with the same signature hold the same items,
/// system items and items known only by position included (HIDE-19).
public struct ItemSetSignature: Hashable, Sendable {
    public let stableKeys: Set<ItemKey>
    public let ownIdentifiers: Set<String>
    public let systemItems: Int
    public let temporaryItems: Int

    public init(_ identities: [ItemIdentity]) {
        var stableKeys: Set<ItemKey> = []
        var ownIdentifiers: Set<String> = []
        var systemItems = 0
        var temporaryItems = 0
        for identity in identities {
            switch identity {
            case .own(let identifier): ownIdentifiers.insert(identifier)
            case .stable(let key): stableKeys.insert(key)
            case .system: systemItems += 1
            case .temporary: temporaryItems += 1
            }
        }
        self.stableKeys = stableKeys
        self.ownIdentifiers = ownIdentifiers
        self.systemItems = systemItems
        self.temporaryItems = temporaryItems
    }
}

/// Whether a reading of the menu bar may become a saved layout (HIDE-19, ADR-FURL-2026-11-06-001).
public enum LayoutSaveGate {
    /// How long the set of items must stay the same: macOS 27.2 kept laying the bar out for 20.7 to 21.0 s after an item
    /// came or went (S0, finding 12).
    public static let settleTime: Duration = .seconds(25)

    public enum HoldReason: String, CaseIterable, Sendable {
        /// An item that is not a system item is known only by its position.
        case temporaryItems
        /// The reading did not find NookBar's own items: its icon and both dividers.
        case ownItemsMissing
        /// A zone was collapsed, so its items are out of the reading.
        case zonesCollapsed
        /// NookBarScanner answered late, partly or not at all.
        case incompleteReading
        /// The main display's menu bar is off screen, as under a full-screen video.
        case menuBarHidden
        case recordingPaused
        /// NookBar is moving items itself.
        case arranging
        /// The set of items changed less than `settleTime` ago.
        case unsettled
    }

    public enum Decision: Equatable, Sendable {
        case record
        case hold(Set<HoldReason>)

        /// The decision in case names, for the log and Copy Diagnostics: `record`, or `hold: ` and the reasons in
        /// `HoldReason`'s order.
        public var logDescription: String {
            switch self {
            case .record:
                "record"
            case .hold(let reasons):
                "hold: " + HoldReason.allCases.filter(reasons.contains).map(\.rawValue).joined(separator: ", ")
            }
        }
    }

    public struct Facts: Sendable {
        public var identities: [ItemIdentity]
        public var ownItemsFound: Bool
        public var zonesCollapsed: Bool
        public var readingIsComplete: Bool
        public var mainMenuBarOnScreen: Bool
        public var recordingPaused: Bool
        public var isArranging: Bool
        /// When the set of items last changed, system items included.
        public var itemSetChangedAt: ContinuousClock.Instant
        public var now: ContinuousClock.Instant

        public init(
            identities: [ItemIdentity],
            ownItemsFound: Bool = true,
            zonesCollapsed: Bool = false,
            readingIsComplete: Bool = true,
            mainMenuBarOnScreen: Bool = true,
            recordingPaused: Bool = false,
            isArranging: Bool = false,
            itemSetChangedAt: ContinuousClock.Instant,
            now: ContinuousClock.Instant
        ) {
            self.identities = identities
            self.ownItemsFound = ownItemsFound
            self.zonesCollapsed = zonesCollapsed
            self.readingIsComplete = readingIsComplete
            self.mainMenuBarOnScreen = mainMenuBarOnScreen
            self.recordingPaused = recordingPaused
            self.isArranging = isArranging
            self.itemSetChangedAt = itemSetChangedAt
            self.now = now
        }
    }

    /// Records only when no reason to hold applies; otherwise holds with every reason that does.
    public static func decide(_ facts: Facts) -> Decision {
        var reasons: Set<HoldReason> = []
        if ItemSetSignature(facts.identities).temporaryItems > 0 {
            reasons.insert(.temporaryItems)
        }
        if !facts.ownItemsFound {
            reasons.insert(.ownItemsMissing)
        }
        if facts.zonesCollapsed {
            reasons.insert(.zonesCollapsed)
        }
        if !facts.readingIsComplete {
            reasons.insert(.incompleteReading)
        }
        if !facts.mainMenuBarOnScreen {
            reasons.insert(.menuBarHidden)
        }
        if facts.recordingPaused {
            reasons.insert(.recordingPaused)
        }
        if facts.isArranging {
            reasons.insert(.arranging)
        }
        if facts.itemSetChangedAt.duration(to: facts.now) < settleTime {
            reasons.insert(.unsettled)
        }
        return reasons.isEmpty ? .record : .hold(reasons)
    }
}
