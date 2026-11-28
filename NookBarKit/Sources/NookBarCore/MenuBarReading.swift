import Foundation

/// An app NookBar asks NookBarScanner to read (SCAN-04): a running regular or accessory app, NookBar included. Its
/// process ID addresses the app for one scan only; nothing is named or saved by it (ADR-FURL-2026-11-28-001).
public struct ScanTarget: Equatable, Sendable {
    public var processIdentifier: Int32
    /// The app's bundle identifier; nil for a process without one, whose items are known only by position.
    public var bundleIdentifier: String?
    /// The app's name as macOS shows it, for Settings › Menu Bar only: never logged or copied.
    public var name: String

    public init(processIdentifier: Int32, bundleIdentifier: String?, name: String) {
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.name = name
    }
}

/// What NookBarScanner found for one app (SCAN-04).
public enum ScanOutcome: String, CaseIterable, Sendable {
    /// Its extras menu bar was read.
    case read
    /// It has no extras menu bar, or runs no Accessibility server at all.
    case noExtrasBar = "no-extras-bar"
    /// It did not answer within the messaging timeout.
    case timedOut = "timed-out"
    /// NookBarScanner was not trusted for Accessibility, so it asked nothing.
    case notTrusted = "not-trusted"
    /// It answered `kAXErrorAPIDisabled` while NookBarScanner was trusted.
    case refused
    /// The scan's deadline passed before NookBarScanner read it, or while it did.
    case notReached = "not-reached"
    /// Any other Accessibility error.
    case failed

    /// Whether an app with this outcome may have items the reading lacks.
    public var leavesReadingIncomplete: Bool {
        switch self {
        case .read, .noExtrasBar, .refused: false
        case .timedOut, .notTrusted, .notReached, .failed: true
        }
    }
}

/// One app of a scan and what NookBarScanner found for it.
public struct AppScan: Equatable, Sendable {
    public var target: ScanTarget
    public var outcome: ScanOutcome

    public init(target: ScanTarget, outcome: ScanOutcome) {
        self.target = target
        self.outcome = outcome
    }
}

/// One status item as a scan found it: what Accessibility reports, and the name of the app that lists it.
public struct ScannedItem: Equatable, Sendable {
    public var reading: ItemReading
    /// For Settings › Menu Bar only: never logged or copied.
    public var appName: String

    public init(reading: ItemReading, appName: String) {
        self.reading = reading
        self.appName = appName
    }
}

/// NookBarScanner's answer to one scan, in NookBarCore's terms (SCAN-04).
public struct MenuBarScan: Equatable, Sendable {
    /// Whether NookBarScanner was trusted for Accessibility through the whole scan.
    public var trusted: Bool
    public var apps: [AppScan]
    /// The items of the apps it read, in the order it listed them.
    public var items: [ScannedItem]
    /// Elements past the reply's cap of 512, which the scan does not hold.
    public var droppedElements: Int
    public var duration: Duration

    public init(
        trusted: Bool, apps: [AppScan], items: [ScannedItem], droppedElements: Int = 0, duration: Duration = .zero
    ) {
        self.trusted = trusted
        self.apps = apps
        self.items = items
        self.droppedElements = droppedElements
        self.duration = duration
    }
}

/// How many items of a reading have each kind of identity (PERF-06).
public struct ItemCounts: Equatable, Sendable {
    public var stable: Int
    public var system: Int
    public var temporary: Int
    public var own: Int

    public init(stable: Int = 0, system: Int = 0, temporary: Int = 0, own: Int = 0) {
        self.stable = stable
        self.system = system
        self.temporary = temporary
        self.own = own
    }

    /// The items NookBar names itself: neither system items nor its own.
    public var nameable: Int { stable + temporary }
}

/// One reading of the menu bar: a scan's items left to right by their frames, with their identities (HIDE-18,
/// HIDE-33), and when it was taken.
public struct MenuBarReading: Equatable, Sendable {
    public let scan: MenuBarScan
    /// The items left to right by their frames.
    public let items: [ScannedItem]
    /// The identity of each of `items`, in the same order.
    public let identities: [ItemIdentity]
    /// When the reply came, on the clock HIDE-19's gate uses.
    public let readAt: ContinuousClock.Instant
    /// When the reply came, for Settings.
    public let readDate: Date
    /// Whether every zone was shown, and none changing, both when the scan began and when its reply came, as NookBar
    /// knows from its own state (HIDE-31): a collapsed zone's items are out of view, so its reading misses them.
    public let zonesShown: Bool

    /// `macOS26` names Control Center's and SystemUIServer's items by macOS 26's rules (`ItemIdentity.identities`).
    public init(
        scan: MenuBarScan, readAt: ContinuousClock.Instant, readDate: Date, zonesShown: Bool = true,
        macOS26: Bool = LockedItems.macOS26Rules
    ) {
        self.scan = scan
        self.zonesShown = zonesShown
        // Left to right; items at the same x keep the scanner's order.
        let items = scan.items.enumerated()
            .sorted { ($0.element.reading.frame.minX, $0.offset) < ($1.element.reading.frame.minX, $1.offset) }
            .map(\.element)
        self.items = items
        self.identities = ItemIdentity.identities(of: items.map(\.reading), macOS26: macOS26)
        self.readAt = readAt
        self.readDate = readDate
    }

    /// Whether the reading may hold every item: NookBarScanner was trusted, no app's outcome leaves it incomplete and
    /// no element was dropped (R3).
    public var isComplete: Bool {
        scan.trusted && scan.droppedElements == 0 && !scan.apps.contains { $0.outcome.leavesReadingIncomplete }
    }

    public var counts: ItemCounts {
        var counts = ItemCounts()
        for identity in identities {
            switch identity {
            case .own: counts.own += 1
            case .stable: counts.stable += 1
            case .system: counts.system += 1
            case .temporary: counts.temporary += 1
            }
        }
        return counts
    }

    /// Whether the reading found NookBar's icon and both dividers by the identifiers NookBar sets on them (HIDE-33).
    public var ownItemsFound: Bool {
        [ControlItem.alwaysHiddenDivider, .hiddenDivider, .icon].allSatisfy { identities.contains(.own($0.identifier)) }
    }

    /// Whether a zone was collapsed or changing while the bar was read, so that its items may be out of the reading
    /// (HIDE-31). The extensions are always on, so listing one says nothing about it.
    public var zonesCollapsed: Bool {
        !zonesShown
    }

    /// How many items are in each zone, by their place against NookBar's two dividers: every item that is not
    /// NookBar's, system items and items known only by position included. Nil when the reading lacks a divider or was
    /// taken while a zone was collapsed (R12).
    private static let controlIdentities: Set<ItemIdentity> = Set(ControlItem.allCases.map { .own($0.identifier) })

    private var dividerIndices: (alwaysHidden: Int, hidden: Int)? {
        guard !zonesCollapsed,
            let alwaysHidden = identities.firstIndex(of: .own(ControlItem.alwaysHiddenDivider.identifier)),
            let hidden = identities.firstIndex(of: .own(ControlItem.hiddenDivider.identifier)),
            alwaysHidden < hidden
        else { return nil }
        return (alwaysHidden, hidden)
    }

    public var zoneCounts: ZoneCounts? {
        guard let indices = dividerIndices else { return nil }
        var counts = ZoneCounts(alwaysHidden: 0, hidden: 0, visible: 0)
        for (index, identity) in identities.enumerated() {
            if case .own = identity {
                continue
            }
            if index < indices.alwaysHidden {
                counts.alwaysHidden += 1
            } else if index < indices.hidden {
                counts.hidden += 1
            } else {
                counts.visible += 1
            }
        }
        return counts
    }

    /// Whether any item other than NookBar's six controls sits left of the always-hidden divider when every zone is
    /// shown and both dividers sit in order; nil when collapsed or incomplete.
    public var hasAlwaysHiddenOccupants: Bool? {
        guard let indices = dividerIndices else { return nil }
        return identities[..<indices.alwaysHidden].contains { !Self.controlIdentities.contains($0) }
    }

    /// Whether Always hidden holds items the owner keeps there (R3 of SPEC-FURL-2026-11-21-001), on the same readings as
    /// `hasAlwaysHiddenOccupants`. Besides NookBar's six controls, an item left of the always-hidden divider counts with
    /// no saved layout; when it is a system, unnamed or locked item, or one of NookBar's own (spacer, group, widget); or
    /// when `saved` keeps it in Always hidden, by its own key, or, while its own key is in no zone, by the first key of
    /// the other form of its app, reading Visible, Hidden, then Always hidden, as `Arrangement.target(present:newItemZone:)`
    /// places it. Another app's named item that `saved` keeps elsewhere or does not know, such as an item launched since
    /// the layout was saved, does not count.
    public func hasAlwaysHiddenOccupants(saved: Arrangement?) -> Bool? {
        guard let indices = dividerIndices else { return nil }
        return identities[..<indices.alwaysHidden].contains { identity in
            guard !Self.controlIdentities.contains(identity) else { return false }
            guard let saved, case .stable(let key) = identity, !LockedItems.isLocked(identity) else { return true }
            if saved.alwaysHidden.contains(key) {
                return true
            }
            guard saved.zone(of: key) == nil else { return false }
            let otherForm = Zone.allCases.flatMap(saved.keys(in:)).first {
                $0.bundleIdentifier == key.bundleIdentifier && ($0.name == nil) != (key.name == nil)
            }
            return otherForm.map { saved.zone(of: $0) == .alwaysHidden } ?? false
        }
    }

    public var signature: ItemSetSignature {
        ItemSetSignature(identities)
    }

    /// How many apps had `outcome`.
    public func apps(_ outcome: ScanOutcome) -> Int {
        scan.apps.count { $0.outcome == outcome }
    }

    /// The names of the apps that timed out, as macOS shows them, once each and in the reading's order, leaving out empty
    /// names: for Settings › Menu Bar only, never logged or copied (SPEC-FURL-2026-11-20-004).
    public var timedOutAppNames: [String] {
        var seen: Set<String> = []
        return scan.apps.compactMap { app in
            guard app.outcome == .timedOut, !app.target.name.isEmpty, seen.insert(app.target.name).inserted else {
                return nil
            }
            return app.target.name
        }
    }

    /// HIDE-19's decision for this reading at the time it was taken: recording is paused while the layout is unsettled
    /// (HIDE-22), and nothing is recorded while NookBar arranges (R4).
    public func decision(
        itemSetChangedAt: ContinuousClock.Instant, mainMenuBarOnScreen: Bool, recordingPaused: Bool = false,
        isArranging: Bool = false
    ) -> LayoutSaveGate.Decision {
        LayoutSaveGate.decide(
            LayoutSaveGate.Facts(
                identities: identities,
                ownItemsFound: ownItemsFound,
                zonesCollapsed: zonesCollapsed,
                readingIsComplete: isComplete,
                mainMenuBarOnScreen: mainMenuBarOnScreen,
                recordingPaused: recordingPaused,
                isArranging: isArranging,
                itemSetChangedAt: itemSetChangedAt,
                now: readAt
            ))
    }

    /// Whether this is a full reading (slice 5): taken with every zone shown, complete, with no item known only by its
    /// position, NookBar's icon and both dividers found in order, and the main display's menu bar on screen. It needs no
    /// settled set of items.
    public func isFull(mainMenuBarOnScreen: Bool) -> Bool {
        guard zonesShown, isComplete, ownItemsFound, mainMenuBarOnScreen else { return false }
        if case .success = ArrangementPlanner.read(identities, zonesShown: zonesShown) {
            return true
        }
        return false
    }

    /// The reading in counts and case names, for the log and Copy Diagnostics (DIAG-03): never a name, a title or a
    /// bundle identifier.
    public var summary: String {
        let counts = counts
        let milliseconds = Int(scan.duration / .milliseconds(1))
        let outcomes = ScanOutcome.allCases.compactMap { outcome in
            apps(outcome) > 0 ? "\(outcome.rawValue) \(apps(outcome))" : nil
        }
        // Typed one part at a time: Xcode 26's compiler gave up on the whole array literal.
        let itemWord = items.count == 1 ? "item" : "items"
        let completeness = isComplete ? "complete" : "partial"
        let read: String =
            "\(items.count) \(itemWord) from \(apps(.read)) of \(scan.apps.count) apps in \(milliseconds) ms, "
            + completeness
        let named: String =
            "\(counts.stable) of \(counts.nameable) named, \(counts.system) system, \(counts.temporary) by position, "
            + "\(counts.own) NookBar's"
        let zones: String =
            zoneCounts.map { "zones: \($0.alwaysHidden) always hidden, \($0.hidden) hidden, \($0.visible) visible" }
            ?? "zones: unknown"
        let outcomeList: String = outcomes.isEmpty ? "none" : outcomes.joined(separator: ", ")
        var parts: [String] = [read, named, zones, "outcomes: " + outcomeList]
        if scan.droppedElements > 0 {
            parts.append("\(scan.droppedElements) elements dropped")
        }
        parts.append(scan.trusted ? "scanner trusted" : "scanner not trusted")
        return parts.joined(separator: "; ")
    }
}

extension MenuBarReading {
    /// The log line of a scan (PERF-06, DIAG-03): its trigger, the reading's counts, whether the main display's menu
    /// bar was on screen, and HIDE-19's decision, in counts and case names only.
    public func logLine(trigger: ScanTrigger, mainMenuBarOnScreen: Bool, decision: LayoutSaveGate.Decision) -> String {
        "Scan \(trigger.rawValue): \(summary); main menu bar \(mainMenuBarOnScreen ? "on screen" : "hidden"); "
            + "layout \(decision.logDescription)"
    }
}

/// How many items a reading has in each zone (R12, DIAG-01).
public struct ZoneCounts: Equatable, Sendable {
    public var alwaysHidden: Int
    public var hidden: Int
    public var visible: Int

    public init(alwaysHidden: Int, hidden: Int, visible: Int) {
        self.alwaysHidden = alwaysHidden
        self.hidden = hidden
        self.visible = visible
    }
}

/// NookBarScanner's latest answer about its own Accessibility trust (SCAN-06).
public enum ScannerTrust: String, Sendable {
    case trusted
    case notTrusted = "not-trusted"
    case noAnswerYet = "no-answer-yet"
}
