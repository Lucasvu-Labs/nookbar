/// Why NookBar reads the menu bar (SCAN-08): events only, never a timer.
public enum ScanTrigger: String, CaseIterable, Sendable {
    case launch
    /// Apps opened, and maybe quit, within one 500 ms window.
    case appsLaunched = "apps-launched"
    /// Apps quit within one 500 ms window, and none opened.
    case appsQuit = "apps-quit"
    case displaysChanged = "displays-changed"
    case readAgain = "read-again"
    case accessibilityGranted = "accessibility-granted"
    /// 25 s after a reading, so that HIDE-19 decides on a bar that has settled.
    case settle
    /// The one retry of a scan that got no reply, a reply cut short by the deadline, or one with an app timed out.
    case retry
    /// Every zone finished showing at the user's request (R10), NookBar's items were found out of order with every
    /// zone shown, or Settings › Menu Bar came to show without a full reading (SPEC-FURL-2026-11-19-001), so that
    /// the reading holds every item.
    case zonesShown = "zones-shown"
    /// The last reading of a run of NookBar's arranging, which NookBar took itself (R1).
    case arranged
    /// The user finished dragging an item in the menu bar.
    case userDrag = "user-drag"
    /// The Space changed while a notch move waits to be tried again, and the main menu bar shows once it settled
    /// (R3 of SPEC-FURL-2026-11-21-006).
    case spaceChanged = "space-changed"

    /// Whether the scan follows something that changes the menu bar, so that a settle scan follows it.
    var followsChange: Bool {
        switch self {
        case .launch, .appsLaunched, .appsQuit, .displaysChanged, .accessibilityGranted, .userDrag: true
        case .readAgain, .settle, .retry, .zonesShown, .arranged, .spaceChanged: false
        }
    }
}

/// When NookBar reads the menu bar (SCAN-05, SCAN-08, HIDE-19's settle scan), as a pure rule over explicit instants of
/// the clock HIDE-19's gate uses, so that tests drive it without waiting.
public struct ScanSchedule: Sendable {
    /// App launches and quits within this window, counted from the first, make one scan.
    public static let appsWindow: Duration = .milliseconds(500)
    /// Delay after an immediate user-drag scan for one follow-up read once Accessibility finishes settling (S0 G2).
    public static let userDragSettleDelay: Duration = .milliseconds(350)
    /// How long after a reading the settle scan runs.
    public static let settleDelay: Duration = LayoutSaveGate.settleTime
    /// The most settle scans that follow one another without an event between them.
    public static let settleScansInARow = 2
    /// Failed scans in a row after which NookBar stops scanning on its own.
    public static let failuresBeforePause = 3

    /// What happened, as NookBar sees it.
    public enum Event: Equatable, Sendable {
        case launch
        /// The set of regular and accessory apps changed; `launched` when at least one opened.
        case appsChanged(launched: Bool)
        case displaysChanged
        case readAgain
        case accessibilityGranted
        /// Every zone shows for a reading that holds every item: at the user's request (R10), NookBar's items out of
        /// order, or Settings › Menu Bar without a full reading (SPEC-FURL-2026-11-19-001).
        case zonesShown
        /// User finished dragging an item in the menu bar: immediate read plus one settled follow-up.
        case userDrag
        /// User finished dragging an item after NookBar already waited for zones and bar to settle: single read.
        case userDragSettled
        /// The Space changed while a notch move waits to be tried again, and the main menu bar shows once it settled:
        /// one read, none while paused (R3 of SPEC-FURL-2026-11-21-006).
        case spaceChanged
    }

    /// How a scan ended.
    public enum Result: Sendable {
        /// No reply: NookBarScanner timed out, was interrupted or is missing.
        case noReply
        case reply(MenuBarReading)
    }

    /// What follows a scan.
    public struct Finish: Equatable, Sendable {
        /// The scan to start right away, if any.
        public var next: ScanTrigger?
        /// Whether this scan's failure began a pause, which NookBar logs once; not when the scan waiting for it ends the
        /// pause at once.
        public var beganPause: Bool

        public init(next: ScanTrigger?, beganPause: Bool) {
            self.next = next
            self.beganPause = beganPause
        }
    }

    public private(set) var isScanning = false
    /// After 3 failed scans in a row, until Read Again, a display change or an app opening.
    public private(set) var isPaused = false
    public private(set) var failureStreak = 0
    /// When the set of items last changed: the first reading with every zone shown, then each such reading whose set
    /// differs from the one before it; readings taken while a zone was collapsed do not count (R3).
    public private(set) var itemSetChangedAt: ContinuousClock.Instant?

    /// The trigger of the scan in flight, and, for a retry, the trigger it repeats.
    private var running: ScanTrigger?
    private var retrying: ScanTrigger?
    /// The one scan asked for while another runs.
    private var queued: ScanTrigger?
    /// The end of the open app window, and whether an app opened in it.
    private var appsDue: ContinuousClock.Instant?
    private var appsLaunched = false
    private var dragSettleDue: ContinuousClock.Instant?
    private var awaitingDragFollowUp = false
    private var settleDue: ContinuousClock.Instant?
    private var settleScans = 0
    private var lastSignature: ItemSetSignature?

    public init() {}

    /// When NookBar should next call `due(at:)`, if anything waits.
    public var nextWake: ContinuousClock.Instant? {
        [appsDue, dragSettleDue, settleDue].compactMap(\.self).min()
    }

    /// Takes an event, and returns the scan to start now, if any.
    public mutating func note(_ event: Event, at now: ContinuousClock.Instant) -> ScanTrigger? {
        switch event {
        case .launch:
            return start(.launch)
        case .appsChanged(let launched):
            if isPaused {
                // Only an app opening ends a pause (SCAN-05).
                guard launched else { return nil }
                isPaused = false
            }
            appsLaunched = appsLaunched || launched
            dragSettleDue = nil
            awaitingDragFollowUp = false
            if appsDue == nil {
                appsDue = now.advanced(by: Self.appsWindow)
            }
            return nil
        case .displaysChanged:
            isPaused = false
            dragSettleDue = nil
            awaitingDragFollowUp = false
            return start(.displaysChanged)
        case .readAgain:
            isPaused = false
            dragSettleDue = nil
            awaitingDragFollowUp = false
            return start(.readAgain)
        case .accessibilityGranted:
            return isPaused ? nil : start(.accessibilityGranted)
        case .zonesShown:
            return isPaused ? nil : start(.zonesShown)
        case .userDrag:
            guard !isPaused else { return nil }
            dragSettleDue = nil
            awaitingDragFollowUp = true
            return start(.userDrag)
        case .userDragSettled:
            guard !isPaused else { return nil }
            dragSettleDue = nil
            awaitingDragFollowUp = false
            return start(.userDrag)
        case .spaceChanged:
            return isPaused ? nil : start(.spaceChanged)
        }
    }

    /// Returns a scan whose time has come, if any; call it again until it returns nil.
    public mutating func due(at now: ContinuousClock.Instant) -> ScanTrigger? {
        if let appsDue, appsDue <= now {
            self.appsDue = nil
            dragSettleDue = nil
            awaitingDragFollowUp = false
            let trigger: ScanTrigger = appsLaunched ? .appsLaunched : .appsQuit
            appsLaunched = false
            return isPaused ? nil : start(trigger)
        }
        if let dragSettleDue, dragSettleDue <= now {
            self.dragSettleDue = nil
            return isPaused ? nil : start(.userDrag)
        }
        if let settleDue, settleDue <= now {
            self.settleDue = nil
            return isPaused ? nil : start(.settle)
        }
        return nil
    }

    /// Takes the end of the scan in flight.
    public mutating func finished(_ result: Result, at now: ContinuousClock.Instant) -> Finish {
        let trigger = running ?? .readAgain
        let repeated = retrying
        running = nil
        retrying = nil
        isScanning = false
        // A retry stands for the scan it repeats.
        let origin = repeated ?? trigger
        switch result {
        case .noReply:
            failureStreak += 1
            if failureStreak >= Self.failuresBeforePause {
                let began = !isPaused
                isPaused = true
                dragSettleDue = nil
                awaitingDragFollowUp = false
                settleDue = nil
                appsDue = nil
                appsLaunched = false
                if let waiting = queued {
                    if Self.endsPause(waiting) {
                        isPaused = false
                    } else {
                        queued = nil
                    }
                }
                return Finish(next: startQueued(), beganPause: began && isPaused)
            }
            if repeated == nil {
                return Finish(next: startRetry(of: origin), beganPause: false)
            }
            awaitingDragFollowUp = false
            return Finish(next: startQueued(), beganPause: false)
        case .reply(let reading):
            failureStreak = 0
            // A reading taken while a zone was collapsed misses that zone's items (finding 23), so it says nothing of
            // the set: only readings with every zone shown move the clock (R3).
            let changed = reading.zonesShown && reading.signature != lastSignature
            if changed {
                lastSignature = reading.signature
                itemSetChangedAt = reading.readAt
            }
            // An app's first answer to a new NookBarScanner may come after the timeout: the retry finds it ready
            // (SPEC-FURL-2026-11-22-005).
            if reading.apps(.notReached) > 0 || reading.apps(.timedOut) > 0, repeated == nil {
                return Finish(next: startRetry(of: origin), beganPause: false)
            }
            // A settle scan that came due during this scan and waits gives way when this reading sets the settle
            // scan anew or rules it out.
            if !reading.scan.trusted {
                dragSettleDue = nil
                awaitingDragFollowUp = false
                settleDue = nil
                settleScans = 0
                dropWaitingSettle()
            } else {
                if origin == .userDrag {
                    let needsFollowUp = awaitingDragFollowUp && reading.zonesShown && queued == nil
                    awaitingDragFollowUp = false
                    if needsFollowUp {
                        dragSettleDue = reading.readAt.advanced(by: Self.userDragSettleDelay)
                    }
                }
                if origin == .settle {
                    settleScans += 1
                    settleDue =
                        changed && settleScans < Self.settleScansInARow
                        ? reading.readAt.advanced(by: Self.settleDelay) : nil
                } else if origin.followsChange || changed {
                    settleScans = 0
                    settleDue = reading.readAt.advanced(by: Self.settleDelay)
                    dropWaitingSettle()
                }
            }
            return Finish(next: startQueued(), beganPause: false)
        }
    }

    /// Starts `trigger` now, or keeps it for after the scan in flight. One scan waits: an event replaces a waiting settle
    /// scan, and Read Again, a display change or an app opening replace a waiting scan that would not end a pause, so
    /// that the scan in flight beginning a pause does not drop them.
    private mutating func start(_ trigger: ScanTrigger) -> ScanTrigger? {
        guard !isScanning else {
            if let waiting = queued, waiting != .settle, !Self.endsPause(trigger) || Self.endsPause(waiting) {
                return nil
            }
            queued = trigger
            return nil
        }
        isScanning = true
        running = trigger
        return trigger
    }

    private mutating func startRetry(of origin: ScanTrigger) -> ScanTrigger {
        isScanning = true
        running = .retry
        retrying = origin
        return .retry
    }

    private mutating func dropWaitingSettle() {
        if queued == .settle {
            queued = nil
        }
    }

    private mutating func startQueued() -> ScanTrigger? {
        guard let waiting = queued else { return nil }
        queued = nil
        return start(waiting)
    }

    /// Read Again, a display change and an app opening end a pause.
    private static func endsPause(_ trigger: ScanTrigger) -> Bool {
        [.readAgain, .displaysChanged, .appsLaunched].contains(trigger)
    }
}
