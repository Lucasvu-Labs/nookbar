import Foundation
import NookBarCore
import Observation

/// One row of Settings › Menu Bar: an item of the last reading, left to right (R8).
public struct MenuBarRow: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// NookBar's own icon.
        case nookBar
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

    public init(appName: String, itemName: String?, kind: Kind) {
        self.appName = appName
        self.itemName = itemName
        self.kind = kind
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

    @ObservationIgnored private let scanner: any ScannerConnecting
    @ObservationIgnored private let apps: any RunningAppsListing
    @ObservationIgnored private let windows: any MenuBarWindowChecking
    @ObservationIgnored private let permissions: PermissionsModel
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let date: () -> Date
    @ObservationIgnored private let sleep: (Duration) async throws -> Void
    @ObservationIgnored private var schedule = ScanSchedule()
    /// The wait for the next due scan: the end of an app window, or a settle scan.
    @ObservationIgnored private var wake: Task<Void, Never>?

    public init(
        scanner: any ScannerConnecting,
        apps: any RunningAppsListing,
        windows: any MenuBarWindowChecking,
        permissions: PermissionsModel,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        date: @escaping () -> Date = { Date() },
        sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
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
            case .own: MenuBarRow(appName: item.appName, itemName: nil, kind: .nookBar)
            case .stable(let key): MenuBarRow(appName: item.appName, itemName: key.name, kind: .named)
            case .system: MenuBarRow(appName: item.appName, itemName: nil, kind: .system)
            case .temporary: MenuBarRow(appName: item.appName, itemName: nil, kind: .unnamed)
            }
        }
    }

    /// Takes an event; a scan starts now, after the 500 ms app window, or after the scan in flight.
    public func note(_ event: ScanSchedule.Event) {
        if let trigger = schedule.note(event, at: now()) {
            start(trigger)
        }
        scheduleWake()
    }

    /// Asks NookBarScanner to read the apps that run now, without waiting on the main actor, so that NookBar's own
    /// Accessibility answers the scanner meanwhile.
    private func start(_ trigger: ScanTrigger) {
        if scannerState == .notAsked {
            scannerState = .reading
        }
        let targets = apps.scanTargets()
        let scanner = scanner
        Task { [weak self] in
            let result: Result<MenuBarScan, any Error>
            do {
                result = .success(try await scanner.scan(targets))
            } catch {
                result = .failure(error)
            }
            // A task closure that only captures `self` weakly can come back from an await off the main actor (slice 3,
            // T7), so the result goes to the main actor explicitly.
            await MainActor.run { self?.finish(trigger, result) }
        }
    }

    private func finish(_ trigger: ScanTrigger, _ result: Result<MenuBarScan, any Error>) {
        let finish: ScanSchedule.Finish
        switch result {
        case .success(let scan):
            let reading = MenuBarReading(scan: scan, readAt: now(), readDate: date())
            permissions.noteScanner(trusted: scan.trusted)
            finish = schedule.finished(.reply(reading), at: reading.readAt)
            let onScreen = windows.mainMenuBarOnScreen
            let decision = reading.decision(
                itemSetChangedAt: schedule.itemSetChangedAt ?? reading.readAt, mainMenuBarOnScreen: onScreen)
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
        if let next = finish.next {
            start(next)
        }
        scheduleWake()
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
}
