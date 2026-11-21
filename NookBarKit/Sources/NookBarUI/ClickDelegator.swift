import Foundation
import NookBarCore
import Observation

/// What a delegated click needs of the zones (R3, R4, D7): a lease shows a zone for the click without changing the zones
/// the user chose, and a collapse the user asks for ends every lease.
@MainActor
public protocol LeaseHolding: AnyObject {
    /// Every item placed and no problem flagged.
    var canArrange: Bool { get }
    /// Whether controls are specifically flagged `.outOfOrder` and repairable before leasing.
    var isOutOfOrder: Bool { get }
    /// Shows `zone` until `endLease(_:)` (Always hidden shows Hidden with it).
    func beginLease(_ zone: Zone) -> UUID
    func endLease(_ id: UUID)
    /// Whether the lease is still on: the user's collapse ends every lease (R4.d).
    func holdsLease(_ id: UUID) -> Bool
    /// Whether `zone` shows and no change of the zones is still settling.
    func isSettled(showing zone: Zone) -> Bool
}

extension LeaseHolding {
    public var isOutOfOrder: Bool { false }
}

/// Clicks a hidden item for the user (BAR-03, BAR-13, R3, R4, D9, ADR-FURL-2026-11-19-002): it refuses first what posts
/// nothing, then shows the item's zone through a lease, reads the bar until the item is in view on the menu bar of the
/// display that holds it, posts one tagged click at its centre through `EventDragger` while NookBar's icon window is on
/// that display, and keeps the lease until the menu closes. Every path ends the lease.
@Observable
public final class ClickDelegator {
    /// How long the lease's zone may take to show and settle.
    public static let settleLimit: Duration = .seconds(1)
    public static let settleGap: Duration = .milliseconds(50)
    /// A reading starts this long after the reply of the one before (R3).
    public static let readingGap: Duration = .milliseconds(100)
    /// Readings start only this long after the zone settled, and at least `minimumReadings` start (R3).
    public static let readingWindow: Duration = .milliseconds(500)
    public static let minimumReadings = 2
    /// How often the drag check is asked again while a menu is open or the mouse is in use (R3).
    public static let safetyGap: Duration = .milliseconds(100)

    /// The last click's result, for Copy Diagnostics.
    public private(set) var lastResult: ClickResult?
    /// True from a click's first check until its lease ends.
    public private(set) var isClicking = false
    /// Called after each click with its result and how many readings it took.
    @ObservationIgnored public var onFinished: ((ClickResult, Int) -> Void)?

    @ObservationIgnored private let zones: any LeaseHolding
    @ObservationIgnored private let scanner: any ScannerConnecting
    @ObservationIgnored private let apps: any RunningAppsListing
    @ObservationIgnored private let clicker: any ItemClicking
    @ObservationIgnored private let conditions: any DragConditionsReading
    @ObservationIgnored private let windows: any MenuBarWindowChecking
    @ObservationIgnored private let displays: () -> [DisplayMetrics]
    @ObservationIgnored private let accessibilityGranted: () -> Bool
    @ObservationIgnored private let menuBarOwner: () -> Int32?
    @ObservationIgnored private let isArranging: () -> Bool
    @ObservationIgnored private let recordsClicks: Bool
    @ObservationIgnored private let repairControls: (@MainActor () async -> Bool)?
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var task: Task<ClickResult, Never>?
    @ObservationIgnored private var stopped = false
    /// How many readings the click under way, or the last one, started.
    @ObservationIgnored public private(set) var readings = 0

    public init(
        zones: any LeaseHolding,
        scanner: any ScannerConnecting,
        apps: any RunningAppsListing,
        clicker: any ItemClicking,
        conditions: any DragConditionsReading,
        windows: any MenuBarWindowChecking,
        displays: @escaping () -> [DisplayMetrics],
        accessibilityGranted: @escaping () -> Bool,
        menuBarOwner: @escaping () -> Int32?,
        isArranging: @escaping () -> Bool = { false },
        recordsClicks: Bool = false,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        repairControls: (@MainActor () async -> Bool)? = nil,
        iconDisplay: @escaping () -> DisplayKey? = { nil }
    ) {
        self.iconDisplay = iconDisplay
        self.zones = zones
        self.scanner = scanner
        self.apps = apps
        self.clicker = clicker
        self.conditions = conditions
        self.windows = windows
        self.displays = displays
        self.accessibilityGranted = accessibilityGranted
        self.menuBarOwner = menuBarOwner
        self.isArranging = isArranging
        self.recordsClicks = recordsClicks
        self.now = now
        self.sleep = sleep
        self.repairControls = repairControls
    }

    /// Why a click would be refused before any zone shows, or nil (R3): Accessibility, macOS's leave to post, a copy
    /// that records, NookBar's items, and a drag check that does not pass.
    public func refusal() -> ClickReason? {
        if !accessibilityGranted() { return .noAccessibility }
        if recordsClicks { return .recording }
        if !clicker.canPost { return .cannotPost }
        if !zones.canArrange, !(zones.isOutOfOrder && repairControls != nil) { return .zonesProblem }
        if isArranging() { return .arranging }
        if let block = DragSafety.block(conditions.conditions()), !block.passes {
            return .blocked(block)
        }
        return nil
    }

    /// Records a click refused before anything started (R3.b), for Copy Diagnostics and the log: nothing is leased,
    /// read or posted.
    public func refuse(_ reason: ClickReason) {
        lastResult = .refused(reason)
        onFinished?(.refused(reason), 0)
    }

    /// Each press of an item that had no room, for the log (BAR-15, R1 of slice 14).
    @ObservationIgnored public var onPress: ((PressOutcome) -> Void)?
    /// What each reading after the lease found for the clicked item, for the log (R3 of SPEC-FURL-2026-11-19-004).
    @ObservationIgnored public var onReading: ((DelegatedClick.ReadingNote) -> Void)?
    /// The display NookBar's icon window is on, which a click must be on too (INV2 of SPEC-FURL-2026-11-19-004).
    @ObservationIgnored private let iconDisplay: () -> DisplayKey?

    /// Clicks `member` with `button`; one click at a time.
    public func click(_ member: BarMember, button: ClickButton) async -> ClickResult {
        guard task == nil, !stopped else { return .refused(.interrupted) }
        readings = 0
        isClicking = true
        let task = Task { @MainActor [weak self] () -> ClickResult in
            guard let self else { return .refused(.interrupted) }
            return await self.run(member, button)
        }
        self.task = task
        let result = await task.value
        self.task = nil
        isClicking = false
        lastResult = result
        onFinished?(result, readings)
        return result
    }

    /// One click: the refusals that post nothing, the lease, the readings, the drag check, the click and the watch of
    /// its menu; the lease ends on every path.
    private func run(_ member: BarMember, _ button: ClickButton) async -> ClickResult {
        if let refusal = refusal() {
            return .refused(refusal)
        }
        if !zones.canArrange {
            guard zones.isOutOfOrder, let repairControls else {
                return .failed(.zonesProblem)
            }
            let repaired = await repairControls()
            guard !stopped, !Task.isCancelled else { return .failed(.interrupted) }
            guard repaired, zones.canArrange else { return .failed(.zonesProblem) }
        }
        let lease = zones.beginLease(member.zone)
        defer { zones.endLease(lease) }
        var waited = Duration.zero
        while !zones.isSettled(showing: member.zone) {
            guard waited < Self.settleLimit else { return .failed(.noRoom) }
            do {
                try await pause(sleep, for: Self.settleGap)
            } catch {
                return .failed(.interrupted)
            }
            waited += Self.settleGap
            guard zones.holdsLease(lease), !stopped else { return .failed(.interrupted) }
        }
        // R3's window counts from the zone settling, the read of the menus' end included.
        let start = now()
        var menusEnd: Double?
        if let owner = menuBarOwner() {
            menusEnd = (try? await performMenusEnd(scanner, owner)) ?? nil
        }
        // R3: the first reading at once, each next one 100 ms after the reply before, starting only within 0.5 s of the
        // zone settling, and at least two.
        var point: ScreenPoint?
        var holder: DisplayMetrics?
        // BAR-15 (R1 of slice 14): the last reading that found the item without a place for it.
        var missed: MenuBarReading?
        // R2 of SPEC-FURL-2026-11-19-004: whether the last reading that worked lacked the item; nil before one worked.
        var lacked: Bool?
        while point == nil {
            if readings > 0 {
                do {
                    try await pause(sleep, for: Self.readingGap)
                } catch {
                    return .failed(.interrupted)
                }
                guard readings < Self.minimumReadings || start.duration(to: now()) < Self.readingWindow else { break }
            }
            guard zones.holdsLease(lease), !stopped else { return .failed(.interrupted) }
            readings += 1
            guard let scan = try? await performScan(scanner, apps.scanTargets()) else { continue }
            let reading = MenuBarReading(scan: scan, readAt: now(), readDate: Date())
            let found = DelegatedClick.place(of: member.key, in: reading, displays: displays(), menusEnd: menusEnd)
            note(found, of: member.key, in: reading)
            switch found {
            case .success(let place):
                point = place.point
                holder = place.display
                lacked = false
            case .failure(.notInReading):
                missed = nil
                lacked = true
            case .failure:
                missed = reading
                lacked = false
            }
        }
        guard var point else {
            if lacked == true {
                return .failed(notShownReason())
            }
            return await press(member, in: missed, button: button, lease: lease)
        }
        var blocked = Duration.zero
        while let block = DragSafety.block(conditions.conditions()) {
            guard block.passes, blocked < DragSafety.waitLimit else { return .failed(.blocked(block)) }
            do {
                try await pause(sleep, for: Self.safetyGap)
            } catch {
                return .failed(.interrupted)
            }
            blocked += Self.safetyGap
        }
        if blocked > .zero {
            // After a wait for a menu or the mouse the bar may have moved: one more reading places the item again.
            readings += 1
            guard let scan = try? await performScan(scanner, apps.scanTargets()) else { return .failed(.noRoom) }
            let reading = MenuBarReading(scan: scan, readAt: now(), readDate: Date())
            let found = DelegatedClick.place(of: member.key, in: reading, displays: displays(), menusEnd: menusEnd)
            note(found, of: member.key, in: reading)
            switch found {
            case .success(let again):
                point = again.point
                holder = again.display
            case .failure(.notInReading): return .failed(notShownReason())
            case .failure: return await press(member, in: reading, button: button, lease: lease)
            }
        }
        // The user may have collapsed the zones meanwhile, and NookBar may have started arranging: no click then.
        guard zones.holdsLease(lease), !stopped, !Task.isCancelled else { return .failed(.interrupted) }
        guard !isArranging() else { return .failed(.arranging) }
        // INV2 of SPEC-FURL-2026-11-19-004: never a click on a display NookBar's windows have left; no press either,
        // since ADR-FURL-2026-11-10-003 presses only an item a reading found with no place.
        guard mayClick(on: holder) else { return .failed(.noRoom) }
        do {
            try await performClick(clicker, point, button)
        } catch DragError.mouseInUse {
            return .failed(.mouseInUse)
        } catch {
            return .failed(.interrupted)
        }
        return await watchMenu(lease: lease)
    }

    /// The member is in no reading (R2 of SPEC-FURL-2026-11-19-004): whether another display is connected, and whether
    /// the display in use, the one that shows NookBar's icon or the only one, has a notch, right of which the menu bar had
    /// no room for it (R1 of SPEC-FURL-2026-11-21-003). With several displays and the icon's unknown, it names no notch.
    private func notShownReason() -> ClickReason {
        let all = displays()
        let inUse = iconDisplay().flatMap { key in all.first { $0.key == key } } ?? (all.count == 1 ? all.first : nil)
        let notch = inUse.map { MenuBarGeometry.notchSpan(of: $0) != nil } ?? false
        return .notShown(otherDisplay: all.count > 1, notch: notch)
    }

    /// Whether a click may go to `holder`'s menu bar (INV2 of SPEC-FURL-2026-11-19-004): with one display always, as
    /// before; with more, only while NookBar's icon window is on that display, and with either display unknown only on
    /// the first display, as before.
    private func mayClick(on holder: DisplayMetrics?) -> Bool {
        let all = displays()
        guard all.count > 1 else { return true }
        if let iconKey = iconDisplay(), let holderKey = holder?.key {
            return iconKey == holderKey
        }
        guard let holder, let first = all.first else { return false }
        return holder.frame == first.frame
    }

    /// Tells the log what a reading found for the clicked item, in case names and numbers only (R3 of
    /// SPEC-FURL-2026-11-19-004).
    private func note(
        _ found: Result<DelegatedClick.Place, DelegatedClick.Miss>, of key: ItemKey, in reading: MenuBarReading
    ) {
        guard let onReading else { return }
        let all = displays()
        let frame = reading.identities.firstIndex(of: .stable(key)).map { reading.items[$0].reading.frame }
        switch found {
        case .success(let place):
            onReading(
                DelegatedClick.ReadingNote(
                    outcome: "placed", display: DisplayPosition.of(place.display.key, in: all), x: frame?.minX))
        case .failure(.notInReading):
            onReading(DelegatedClick.ReadingNote(outcome: DelegatedClick.Miss.notInReading.rawValue))
        case .failure(let miss):
            let holder = frame.flatMap { MenuBarGeometry.display(holding: $0, in: all) }
            onReading(
                DelegatedClick.ReadingNote(
                    outcome: miss.rawValue, display: DisplayPosition.of(holder?.key, in: all), x: frame?.minX))
        }
    }

    /// Watches the menu a click or a press opened, until it closes, the zones collapse or NookBar stops (BAR-13).
    private func watchMenu(lease: UUID) async -> ClickResult {
        var watch = MenuWatch()
        let clickedAt = now()
        while true {
            do {
                try await pause(sleep, for: MenuWatch.interval)
            } catch {
                return .clicked(.stopped)
            }
            guard !stopped else { return .clicked(.stopped) }
            guard zones.holdsLease(lease) else { return .clicked(.zonesCollapsed) }
            if case .end(let ending) = watch.read(
                menuOpen: windows.isMenuOpen, elapsed: clickedAt.duration(to: now()))
            {
                return .clicked(ending)
            }
        }
    }

    /// BAR-15 (R1 of slice 14): a left click whose reading found the item but could not place it on the bar asks
    /// NookBarScanner to press it once; `pressed` keeps the lease and watches the menu as a click does, and any other
    /// answer, a right click or an item no reading found end with no room, never retried.
    private func press(
        _ member: BarMember, in reading: MenuBarReading?, button: ClickButton, lease: UUID
    ) async -> ClickResult {
        guard button == .left, let reading, let target = PressTarget(key: member.key, in: reading)
        else {
            return .failed(.noRoom)
        }
        // As before a click: the user may have collapsed the zones meanwhile, and NookBar may have started arranging.
        guard zones.holdsLease(lease), !stopped, !Task.isCancelled else { return .failed(.interrupted) }
        guard !isArranging() else { return .failed(.arranging) }
        let processes = apps.scanTargets().filter { $0.bundleIdentifier == target.bundleIdentifier }
        let outcome: PressOutcome
        if processes.count == 1, let process = processes.first {
            outcome =
                (try? await performPress(scanner, process.processIdentifier, target)) ?? .timedOut
        } else {
            outcome = .notFound
        }
        onPress?(outcome)
        guard outcome == .pressed else { return .failed(.noRoom) }
        guard !stopped else { return .clicked(.stopped) }
        guard zones.holdsLease(lease) else { return .clicked(.zonesCollapsed) }
        return await watchMenu(lease: lease)
    }

    /// Quitting: the click under way ends its lease and posts nothing more (HIDE-34, INV1).
    public func stop() {
        stopped = true
        task?.cancel()
    }
}

/// The app menus' end off the main actor, so that the caller comes back to it after the `await` (as `pause` does).
@concurrent
nonisolated func performMenusEnd(_ scanner: any ScannerConnecting, _ processIdentifier: Int32) async throws -> Double? {
    try await scanner.menusEnd(of: processIdentifier)
}

/// A press off the main actor (BAR-15), so that the caller comes back to it after the `await`.
@concurrent
nonisolated func performPress(
    _ scanner: any ScannerConnecting, _ processIdentifier: Int32, _ target: PressTarget
) async throws -> PressOutcome {
    try await scanner.press(
        processIdentifier: processIdentifier, identifier: target.identifier, title: target.title,
        description: target.description)
}

/// A click off the main actor, so that the caller comes back to it after the `await` (as `pause` does).
@concurrent
nonisolated func performClick(_ clicker: any ItemClicking, _ point: ScreenPoint, _ button: ClickButton) async throws {
    try await clicker.click(at: point, button: button)
}
