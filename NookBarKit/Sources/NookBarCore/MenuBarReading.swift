import Foundation

/// An app NookBar asks NookBarScanner to read (SCAN-04): a running regular or accessory app, NookBar included. Its
/// process ID addresses the app for one scan only; nothing is named or saved by it (ADR-FURL-2026-11-06-001).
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

    public init(scan: MenuBarScan, readAt: ContinuousClock.Instant, readDate: Date) {
        self.scan = scan
        // Left to right; items at the same x keep the scanner's order.
        let items = scan.items.enumerated()
            .sorted { ($0.element.reading.frame.minX, $0.offset) < ($1.element.reading.frame.minX, $1.offset) }
            .map(\.element)
        self.items = items
        self.identities = ItemIdentity.identities(of: items.map(\.reading))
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

    /// Whether the reading found NookBar's icon by the identifier NookBar sets on it (HIDE-33).
    public var ownItemsFound: Bool {
        identities.contains(.own(ControlItem.icon.identifier))
    }

    public var signature: ItemSetSignature {
        ItemSetSignature(identities)
    }

    /// How many apps had `outcome`.
    public func apps(_ outcome: ScanOutcome) -> Int {
        scan.apps.count { $0.outcome == outcome }
    }

    /// HIDE-19's decision for this reading at the time it was taken. Slice 3 records nothing, so recording is never
    /// paused and NookBar never arranges.
    public func decision(itemSetChangedAt: ContinuousClock.Instant, mainMenuBarOnScreen: Bool)
        -> LayoutSaveGate.Decision
    {
        LayoutSaveGate.decide(
            LayoutSaveGate.Facts(
                identities: identities,
                ownItemsFound: ownItemsFound,
                readingIsComplete: isComplete,
                mainMenuBarOnScreen: mainMenuBarOnScreen,
                itemSetChangedAt: itemSetChangedAt,
                now: readAt
            ))
    }

    /// The reading in counts and case names, for the log and Copy Diagnostics (DIAG-03): never a name, a title or a
    /// bundle identifier.
    public var summary: String {
        let counts = counts
        let milliseconds = Int(scan.duration / .milliseconds(1))
        let outcomes = ScanOutcome.allCases.compactMap { outcome in
            apps(outcome) > 0 ? "\(outcome.rawValue) \(apps(outcome))" : nil
        }
        var parts = [
            "\(items.count) \(items.count == 1 ? "item" : "items") from \(apps(.read)) of \(scan.apps.count) apps in "
                + "\(milliseconds) ms, \(isComplete ? "complete" : "partial")",
            "\(counts.stable) of \(counts.nameable) named, \(counts.system) system, \(counts.temporary) by position, "
                + "\(counts.own) NookBar's",
            "outcomes: " + (outcomes.isEmpty ? "none" : outcomes.joined(separator: ", ")),
        ]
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

/// NookBarScanner's latest answer about its own Accessibility trust (SCAN-06).
public enum ScannerTrust: String, Sendable {
    case trusted
    case notTrusted = "not-trusted"
    case noAnswerYet = "no-answer-yet"
}
