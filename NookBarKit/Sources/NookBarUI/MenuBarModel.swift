import Foundation
import NookBarCore
import Observation

/// One row of Settings › Menu Bar: an item of the last reading, left to right (R8).
public struct MenuBarRow: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// One of NookBar's own items: its icon, a divider or an extension; nil for another of its items.
        case nookBar(ControlItem?)
        /// Named by its app's bundle, and its identifier, description or title when the app has several items.
        case named
        /// One of macOS's own items, which MenuBarAgent hosts.
        case system
        /// Known only by its place in the bar.
        case unnamed
    }

    public var appName: String
    /// The item's own name, when its app lists several.
    public var itemName: String?
    public var kind: Kind
    /// macOS does not let the item move (HIDE-12).
    public var locked: Bool

    public init(appName: String, itemName: String?, kind: Kind, locked: Bool = false) {
        self.appName = appName
        self.itemName = itemName
        self.kind = kind
        self.locked = locked
    }
}

/// Reads the menu bar through NookBarScanner when something happens, never on a timer (SCAN-03, SCAN-05, SCAN-08), and
/// keeps what Settings › Menu Bar shows: the last reading, the last complete one, HIDE-19's decision and NookBarScanner's
/// state (R4 to R8). Nothing here moves or saves anything.
@Observable
public final class MenuBarModel {
    /// What NookBarScanner is doing, as Settings › Menu Bar shows it.
    public enum ScannerState: Equatable, Sendable {
        case notAsked
        case reading
        case answered
        case notAnswering
    }

    public private(set) var scannerState: ScannerState = .notAsked
    /// The last reading, complete or not.
    public private(set) var reading: MenuBarReading?
    /// The last complete reading.
    public private(set) var lastComplete: MenuBarReading?
    /// HIDE-19's decision on the last reading; none while NookBarScanner does not answer.
    public private(set) var decision: LayoutSaveGate.Decision?
    /// Whether the main display's menu bar was on screen at the last reading.
    public private(set) var mainMenuBarOnScreen = true

    /// Called after each scan that got a reply, for the log: its trigger, its reading, whether the main display's
    /// menu bar was on screen, and the decision.
    @ObservationIgnored public var onScan: ((ScanTrigger, MenuBarReading, Bool, LayoutSaveGate.Decision) -> Void)?
    /// Called once when NookBarScanner stops answering, with the error, and not again until it answers.
    @ObservationIgnored public var onNotAnswering: ((ScanTrigger, any Error) -> Void)?
    /// Called once when NookBar stops scanning on its own after 3 failed scans (SCAN-05).
    @ObservationIgnored public var onPause: (() -> Void)?
    /// Called once after the launch is noted, when the first scan that began after it ends, with a reply or a
    /// failure, whatever trigger it carries, or when scanning pauses first: the launch's scan can wait behind another
    /// and be replaced by Read Again, a display change or an app opening (HIDE-17, R8).
    @ObservationIgnored public var onLaunchScanEnded: (() -> Void)?
    /// Where the launch's scan is: not noted yet, waiting, read by a scan that began after it, or ended.
    private enum LaunchScan {
        case notNoted, noted, running, ended
    }
    @ObservationIgnored private var launchScan = LaunchScan.notNoted

    @ObservationIgnored private let scanner: any ScannerConnecting
    @ObservationIgnored private let apps: any RunningAppsListing
    @ObservationIgnored private let windows: any MenuBarWindowChecking
    @ObservationIgnored private let permissions: PermissionsModel
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let date: () -> Date
    @ObservationIgnored private let sleep: (Duration) async throws -> Void
    /// Whether recording layouts is paused: after an unclean session, until slice 5 sees the bar match (HIDE-22).
    @ObservationIgnored private let recordingPaused: () -> Bool
    /// Whether every zone shows and none is changing, as `ZonesController` knows it (HIDE-31).
    @ObservationIgnored private let zonesShown: () -> Bool
    /// Whether NookBar is arranging items, so that nothing is recorded from readings taken meanwhile (R4).
    @ObservationIgnored private let isArranging: () -> Bool
    @ObservationIgnored private var schedule = ScanSchedule()
    /// The wait for the next due scan: the end of an app window, a drag settle, or a 25 s settle scan.
    @ObservationIgnored private var wake: Task<Void, Never>?
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var stopped = false

    public init(
        scanner: any ScannerConnecting,
        apps: any RunningAppsListing,
        windows: any MenuBarWindowChecking,
        permissions: PermissionsModel,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        date: @escaping () -> Date = { Date() },
        sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        recordingPaused: @escaping () -> Bool = { false },
        zonesShown: @escaping () -> Bool = { true },
        isArranging: @escaping () -> Bool = { false }
    ) {
        self.recordingPaused = recordingPaused
        self.zonesShown = zonesShown
        self.isArranging = isArranging
        self.scanner = scanner
        self.apps = apps
        self.windows = windows
        self.permissions = permissions
        self.now = now
        self.date = date
        self.sleep = sleep
    }

    /// The reading the list shows: the last one, or the last complete one while NookBarScanner does not answer.
    public var shown: MenuBarReading? {
        scannerState == .notAnswering ? lastComplete : reading
    }

    /// Whether the list is the last complete reading while NookBarScanner does not answer.
    public var isStale: Bool {
        scannerState == .notAnswering && lastComplete != nil
    }

    /// The rows of `shown`, left to right.
    public var rows: [MenuBarRow] {
        guard let shown else { return [] }
        return zip(shown.items, shown.identities).map { item, identity in
            switch identity {
            case .own:
                MenuBarRow(appName: item.appName, itemName: nil, kind: .nookBar(ControlItem(identity)))
            case .stable(let key):
                MenuBarRow(
                    appName: item.appName, itemName: key.name, kind: .named, locked: LockedItems.isLocked(identity))
            case .system: MenuBarRow(appName: item.appName, itemName: nil, kind: .system, locked: true)
            case .temporary: MenuBarRow(appName: item.appName, itemName: nil, kind: .unnamed)
            }
        }
    }

    /// Takes an event; a scan starts now, after the 500 ms app window, or after the scan in flight.
    public func note(_ event: ScanSchedule.Event) {
        guard !stopped else { return }
        if event == .launch, launchScan == .notNoted {
            launchScan = .noted
        }
        if let trigger = schedule.note(event, at: now()) {
            start(trigger)
        }
        scheduleWake()
    }

    /// Triggers a single settled user-drag scan and waits until no scan remains in flight.
    public func scanUserDragAndWait() async {
        await noteAndWait(.userDragSettled)
    }

    /// Takes an event as `note(_:)` does, then waits until no scan remains in flight: the one the event started, and
    /// the one it waits behind.
    public func noteAndWait(_ event: ScanSchedule.Event) async {
        guard !stopped else { return }
        if let trigger = schedule.note(event, at: now()) {
            start(trigger)
        }
        scheduleWake()
        guard schedule.isScanning else { return }
        await withCheckedContinuation { continuation in
            idleWaiters.append(continuation)
        }
    }

    public func stop() {
        stopped = true
        wake?.cancel()
        wake = nil
        flushIdleWaiters()
    }

    private func flushIdleWaiters() {
        guard !idleWaiters.isEmpty else { return }
        let waiters = idleWaiters
        idleWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    /// Asks NookBarScanner to read the apps that run now, without waiting on the main actor, so that NookBar's own
    /// Accessibility answers the scanner meanwhile.
    private func start(_ trigger: ScanTrigger) {
        if launchScan == .noted {
            launchScan = .running
        }
        if scannerState == .notAsked {
            scannerState = .reading
        }
        let targets = apps.scanTargets()
        let scanner = scanner
        // A reading holds every item only if every zone showed both when it began and when it ended (HIDE-31).
        let shownAtStart = zonesShown()
        Task { [weak self] in
            let result: Result<MenuBarScan, any Error>
            do {
                result = .success(try await scanner.scan(targets))
            } catch {
                result = .failure(error)
            }
            // A task closure that only captures `self` weakly can come back from an await off the main actor (slice 3,
            // T7), so the result goes to the main actor explicitly.
            await MainActor.run { self?.finish(trigger, result, zonesShownAtStart: shownAtStart) }
        }
    }

    private func finish(_ trigger: ScanTrigger, _ result: Result<MenuBarScan, any Error>, zonesShownAtStart: Bool) {
        guard !stopped else {
            flushIdleWaiters()
            return
        }
        let finish: ScanSchedule.Finish
        switch result {
        case .success(let scan):
            let reading = MenuBarReading(
                scan: scan, readAt: now(), readDate: date(), zonesShown: zonesShownAtStart && zonesShown())
            permissions.noteScanner(trusted: scan.trusted)
            finish = schedule.finished(.reply(reading), at: reading.readAt)
            let onScreen = windows.mainMenuBarOnScreen
            let decision = reading.decision(
                itemSetChangedAt: schedule.itemSetChangedAt ?? reading.readAt, mainMenuBarOnScreen: onScreen,
                recordingPaused: recordingPaused(), isArranging: isArranging())
            self.reading = reading
            if reading.isComplete {
                lastComplete = reading
            }
            self.decision = decision
            mainMenuBarOnScreen = onScreen
            scannerState = .answered
            onScan?(trigger, reading, onScreen, decision)
        case .failure(let error):
            let wasAnswering = scannerState != .notAnswering
            scannerState = .notAnswering
            // Nothing is decided from a reading NookBarScanner can no longer confirm (R5).
            decision = nil
            finish = schedule.finished(.noReply, at: now())
            if wasAnswering {
                onNotAnswering?(trigger, error)
            }
            if finish.beganPause {
                onPause?()
            }
        }
        // The scan that ended began after the launch was noted, or a pause dropped the launch's scan that waited. A launch
        // scan that answered but that the deadline cut short, or in which an app timed out, ends the launch with its
        // retry, which still reads every zone shown, so that NookBar has a full reading from launch (R9 of
        // SPEC-FURL-2026-11-20-003, R2 of SPEC-FURL-2026-11-22-005).
        var answered = false
        if case .success = result {
            answered = true
        }
        let retriesLaunchScan = answered && launchScan == .running && finish.next == .retry
        if !retriesLaunchScan, launchScan == .running || (launchScan == .noted && finish.beganPause) {
            launchScan = .ended
            onLaunchScanEnded?()
        }
        if let next = finish.next {
            start(next)
        }
        scheduleWake()
        if !schedule.isScanning {
            flushIdleWaiters()
        }
    }

    /// Waits for the schedule's next due scan, if any, replacing the wait before it.
    private func scheduleWake() {
        wake?.cancel()
        wake = nil
        guard let due = schedule.nextWake else { return }
        let delay = max(now().duration(to: due), .zero)
        let sleep = sleep
        wake = Task { [weak self] in
            do {
                try await sleep(delay)
            } catch {
                return
            }
            await MainActor.run {
                // A wait that `scheduleWake()` replaced after its sleep ended is cancelled by then, and stays asleep.
                guard !Task.isCancelled else { return }
                self?.wakeUp()
            }
        }
    }

    /// Starts every scan whose time has come, then waits for the next one.
    private func wakeUp() {
        while let trigger = schedule.due(at: now()) {
            start(trigger)
        }
        scheduleWake()
    }

    /// Read Again.
    public func readAgain() {
        note(.readAgain)
    }

    /// Takes the last reading of a run of NookBar's arranging, which it took itself (`arranged`), so that the list and
    /// the log show the bar as the run left it; the schedule is not involved.
    public func take(arranged reading: MenuBarReading) {
        let onScreen = windows.mainMenuBarOnScreen
        let decision = reading.decision(
            itemSetChangedAt: schedule.itemSetChangedAt ?? reading.readAt, mainMenuBarOnScreen: onScreen,
            recordingPaused: recordingPaused(), isArranging: isArranging())
        self.reading = reading
        if reading.isComplete {
            lastComplete = reading
        }
        self.decision = decision
        mainMenuBarOnScreen = onScreen
        scannerState = .answered
        onScan?(.arranged, reading, onScreen, decision)
    }
}

/// Coordinates menu-bar scans after a user ⌘-drag in the menu bar without altering the user's chosen visibility:
/// when every zone is already shown, triggers an immediate scan plus one 350 ms settled follow-up; when a zone is
/// collapsed or settling, temporarily leases Always Hidden until zones settle and the scan completes.
@MainActor
public final class UserDragSync {
    public static let defaultLeaseSettleWait = ScanSchedule.userDragSettleDelay
    public static let maxZonesWaitSteps = 40

    private let everyZoneShown: () -> Bool
    private let accessibilityGranted: () -> Bool
    private let beginLease: () -> UUID
    private let endLease: (UUID) -> Void
    private let scanWithFollowUp: () -> Void
    private let scanSettledAndWait: () async -> Void
    private let now: () -> ContinuousClock.Instant
    private let sleep: @Sendable (Duration) async throws -> Void
    private let leaseSettleWait: Duration
    private var activeLease: UUID?
    private var syncTask: Task<Void, Never>?

    public init(
        everyZoneShown: @escaping () -> Bool,
        accessibilityGranted: @escaping () -> Bool,
        beginLease: @escaping () -> UUID,
        endLease: @escaping (UUID) -> Void,
        scanWithFollowUp: @escaping () -> Void,
        scanSettledAndWait: @escaping () async -> Void,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        leaseSettleWait: Duration = UserDragSync.defaultLeaseSettleWait
    ) {
        self.everyZoneShown = everyZoneShown
        self.accessibilityGranted = accessibilityGranted
        self.beginLease = beginLease
        self.endLease = endLease
        self.scanWithFollowUp = scanWithFollowUp
        self.scanSettledAndWait = scanSettledAndWait
        self.now = now
        self.sleep = sleep
        self.leaseSettleWait = leaseSettleWait
    }

    public func handleDrag() {
        syncTask?.cancel()
        syncTask = nil

        if everyZoneShown(), activeLease == nil {
            scanWithFollowUp()
            return
        }
        guard accessibilityGranted() else {
            releaseLease()
            scanWithFollowUp()
            return
        }

        if activeLease == nil {
            activeLease = beginLease()
        }
        let readyAt = now().advanced(by: leaseSettleWait)
        syncTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    self.releaseLease()
                }
            }
            let remaining = self.now().duration(to: readyAt)
            if remaining > .zero {
                do {
                    try await pause(self.sleep, for: remaining)
                } catch {
                    return
                }
            }
            for _ in 0..<Self.maxZonesWaitSteps where !Task.isCancelled && !self.everyZoneShown() {
                do {
                    try await pause(self.sleep, for: .milliseconds(50))
                } catch {
                    return
                }
            }
            guard !Task.isCancelled else { return }
            await self.scanSettledAndWait()
        }
    }

    public func stop() {
        syncTask?.cancel()
        syncTask = nil
        releaseLease()
    }

    private func releaseLease() {
        guard let lease = activeLease else { return }
        activeLease = nil
        endLease(lease)
    }
}
