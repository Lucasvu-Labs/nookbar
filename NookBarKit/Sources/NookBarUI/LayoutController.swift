import Foundation
import NookBarCore
import Observation

/// NookBar's own items as a run of arranging needs them (R1, D4, D9): whether every zone shows, whether NookBar may
/// arrange now, the horizontal extent of its items' windows as AppKit reports them, and the hold that keeps every zone
/// shown while it arranges. `ZonesController` is the one in the app; tests stand in a fake.
@MainActor
public protocol ZoneHolding: AnyObject {
    var everyZoneShown: Bool { get }
    /// Every item placed and no problem flagged.
    var canArrange: Bool { get }
    /// Each of NookBar's items from its window's left edge to its right edge, as AppKit reports them (finding 18).
    var ownSpans: [ControlItem: ClosedRange<Double>] { get }
    /// Shows every zone until `endArranging()`, keeping what the user asks meanwhile for after.
    func beginArranging()
    func endArranging()
}

/// What `LayoutController` tells the log (R9, DIAG-03), in case names and numbers only.
public enum LayoutEvent: Equatable, Sendable {
    public enum Resume: String, Sendable {
        case matched
        case noLayout = "no-layout"
        case restored
        case applied
        case kept
    }

    case saved(LayoutCounts, created: Bool)
    case planned(ArrangeJob.Kind, moves: Int, pass: Int)
    case finished(ArrangeJob.Kind, ArrangeResult)
    case unsettled
    case resumed(Resume)
    case unplaced(Int)
    /// NookBar's own items as Accessibility frames them in the first reading with every zone shown (Q15).
    case accessibilityFrames([ControlItem: ScreenRect])

    public var logLine: String {
        switch self {
        case .saved(let counts, let created):
            return "\(created ? "Created" : "Saved") the layout: \(counts.description)"
        case .planned(let kind, let moves, let pass):
            return "Arranging (\(kind.rawValue)), pass \(pass): \(moves) \(moves == 1 ? "move" : "moves") planned"
        case .finished(let kind, let result):
            return "Arranged (\(kind.rawValue)): \(result.logDescription)"
        case .unsettled:
            return "Layout marked unsettled: NookBar's drags left the menu bar away from the saved layout"
        case .resumed(.matched):
            return "Layout matches the saved one; recording resumes"
        case .resumed(.noLayout):
            return "No layout is saved yet; recording resumes"
        case .resumed(.restored):
            return "Restored the saved layout; recording resumes"
        case .resumed(.applied):
            return "Arranged as asked and saved; recording resumes"
        case .resumed(.kept):
            return "Kept the menu bar as the saved layout; recording resumes"
        case .unplaced(let count):
            return "New items recorded as unplaced: \(count)"
        case .accessibilityFrames(let frames):
            let items = ControlItem.allCases.map { control in
                frames[control].map { "\(control.rawValue) at \(Int($0.minX)), \(Int($0.width)) pt" }
                    ?? "\(control.rawValue) not read"
            }
            return "Accessibility frames of NookBar's items: " + items.joined(separator: "; ")
        }
    }
}

/// One row of Settings › Menu Bar's arrangement: an item of the last full reading, by key, with its app's name (R9).
public struct ArrangementRow: Equatable, Identifiable, Sendable {
    public var key: ItemKey
    /// For Settings only: never logged or copied.
    public var appName: String
    public var itemName: String?

    public var id: ItemKey { key }

    public init(key: ItemKey, appName: String, itemName: String?) {
        self.key = key
        self.appName = appName
        self.itemName = itemName
    }
}

/// The last run of arranging, for Settings and Copy Diagnostics.
public struct LastArrangement: Equatable, Sendable {
    public var kind: ArrangeJob.Kind
    public var result: ArrangeResult

    public init(kind: ArrangeJob.Kind, result: ArrangeResult) {
        self.kind = kind
        self.result = result
    }

    /// In case names and numbers (DIAG-03).
    public var description: String {
        "\(kind.rawValue), \(result.logDescription)"
    }
}

/// The saved layout and NookBar's arranging (HIDE-01, HIDE-07, HIDE-19, HIDE-22, HIDE-24, HIDE-25, R1 to R6, R9): it
/// records full readings the gate allows into `profiles.json`, places new items, moves items with tagged ⌘-drags as
/// the user arranges them in Settings, keeps `layoutUnsettled`, and is the model of Settings › Menu Bar's arrangement.
@Observable
public final class LayoutController {
    public enum Activity: Equatable, Sendable {
        case idle
        /// Edits wait for their quiet period.
        case waiting
        case running(ArrangeJob.Kind, moved: Int, of: Int)
    }

    /// How long Settings' edits wait for another before they run (R9).
    public static let editQuiet: Duration = .milliseconds(500)
    /// How long a run waits for every zone to show.
    public static let showWait: Duration = .seconds(2)
    /// Two readings this far apart must agree on the frames, within `frameTolerance`, at most `settleTries` times.
    public static let settleGap: Duration = .milliseconds(300)
    public static let settleTries = 5
    public static let frameTolerance = 1.0
    /// After a drag, a reading every `landingGap` until the item landed, for `landingLimit` at most: Accessibility
    /// showed a dragged item's new place 0.07 to 2.2 s after the release (S0, G2).
    public static let landingGap: Duration = .milliseconds(150)
    public static let landingLimit: Duration = .milliseconds(2500)
    /// How often a run asks again while a menu is open or the mouse is in use (R5).
    public static let safetyGap: Duration = .milliseconds(100)

    public private(set) var profiles: ProfileSet?
    /// The last full reading, which the arrangement in Settings shows.
    public private(set) var lastFullReading: MenuBarReading?
    public private(set) var activity: Activity = .idle
    public private(set) var lastArrangement: LastArrangement?
    public private(set) var dragsThisSession = 0
    /// True from a run's hold on the zones until it ends; readings meanwhile record nothing (R4).
    public private(set) var isArranging = false
    /// Edits waiting for their quiet period.
    public private(set) var pendingEdits: [ArrangementEdit] = []
    /// Edits a run is applying now.
    public private(set) var runningEdits: [ArrangementEdit] = []

    @ObservationIgnored public var onEvent: ((LayoutEvent) -> Void)?
    /// Called with the last reading of each run, so that Settings › Menu Bar and the log show it (`arranged`).
    @ObservationIgnored public var onArranged: ((MenuBarReading) -> Void)?

    @ObservationIgnored private let store: any LayoutStoring
    @ObservationIgnored private let settings: any SettingsStoring
    @ObservationIgnored private let scanner: any ScannerConnecting
    @ObservationIgnored private let apps: any RunningAppsListing
    @ObservationIgnored private let zones: any ZoneHolding
    @ObservationIgnored private let dragger: any ItemDragging
    @ObservationIgnored private let conditions: any DragConditionsReading
    @ObservationIgnored private let displays: () -> [DisplayMetrics]
    @ObservationIgnored private let accessibilityGranted: () -> Bool
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let date: () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private let newID: () -> UUID
    /// New items NookBar tried to place this session, which it does not try again (HIDE-07).
    @ObservationIgnored private var attempted: Set<ItemKey> = []
    @ObservationIgnored private var queue: [ArrangeJob] = []
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var editWait: Task<Void, Never>?
    @ObservationIgnored private var framesLogged = false
    /// The arrangement the run in progress moves toward, once it has one: what an Apply saves when its last reading
    /// misses apps that did not answer in time (R12).
    @ObservationIgnored private var runTarget: Arrangement?
    /// `dragsThisSession` when the run in progress began.
    @ObservationIgnored private var dragsBeforeRun = 0
    /// A Debug or measure copy that records its drags instead of posting them (R7), so that Settings says so.
    @ObservationIgnored public let recordsDrags: Bool
    /// Set by `stop()`: NookBar quits, so no reading, edit or run starts anything any more (HIDE-34).
    @ObservationIgnored private var stopped = false
    /// The runner holds every zone shown, from a run that will show them until the queue is empty (D9).
    @ObservationIgnored private var holdsZones = false

    public init(
        store: any LayoutStoring,
        settings: any SettingsStoring,
        scanner: any ScannerConnecting,
        apps: any RunningAppsListing,
        zones: any ZoneHolding,
        dragger: any ItemDragging,
        conditions: any DragConditionsReading,
        displays: @escaping () -> [DisplayMetrics],
        accessibilityGranted: @escaping () -> Bool,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        date: @escaping () -> Date = { Date() },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        newID: @escaping () -> UUID = { UUID() },
        recordsDrags: Bool = false
    ) {
        self.store = store
        self.settings = settings
        self.scanner = scanner
        self.apps = apps
        self.zones = zones
        self.dragger = dragger
        self.conditions = conditions
        self.displays = displays
        self.accessibilityGranted = accessibilityGranted
        self.now = now
        self.date = date
        self.sleep = sleep
        self.newID = newID
        self.recordsDrags = recordsDrags
        profiles = store.profiles
    }

    // MARK: - What Settings reads and changes

    /// Whether NookBar may drag: Accessibility granted and macOS's leave to post events (PERM-04, R7).
    public var canDrag: Bool {
        accessibilityGranted() && dragger.canPost
    }

    /// Whether Accessibility is granted; `canDrag` needs macOS's leave to post events as well.
    public var accessibilityAllowed: Bool {
        accessibilityGranted()
    }

    /// Whether the layout is unsettled after an unclean session or NookBar's own failed drags (HIDE-22).
    public var isUnsettled: Bool {
        access(keyPath: \.isUnsettled)
        return settings.settings.layoutUnsettled
    }

    /// The zone new items go to (HIDE-07), in `settings.json`.
    public var newItemZone: Zone {
        get {
            access(keyPath: \.newItemZone)
            return settings.settings.menuBar.newItemZone
        }
        set {
            guard newValue != settings.settings.menuBar.newItemZone else { return }
            withMutation(keyPath: \.newItemZone) {
                var changed = settings.settings
                changed.menuBar.newItemZone = newValue
                settings.update(changed)
            }
        }
    }

    /// Reads the settings again, as after Reset All Settings.
    public func reloadSettings() {
        withMutation(keyPath: \.newItemZone) {}
        withMutation(keyPath: \.isUnsettled) {}
    }

    /// The arrangement Settings shows: the last full reading's, with the edits waiting or running applied; nil before a
    /// full reading.
    public var editorArrangement: Arrangement? {
        guard let reading = lastFullReading, let observed = observed(reading) else { return nil }
        return observed.applying(runningEdits + queuedEdits + pendingEdits)
    }

    /// The rows of `zone`: the keys of the last full reading, in the editor's order, with their apps' names. A saved key
    /// whose app does not run has no row and keeps its zone (R9).
    public func rows(in zone: Zone) -> [ArrangementRow] {
        guard let reading = lastFullReading, let arrangement = editorArrangement else { return [] }
        return arrangement.keys(in: zone).compactMap { key in
            guard let index = reading.identities.firstIndex(of: .stable(key)) else { return nil }
            return ArrangementRow(key: key, appName: reading.items[index].appName, itemName: key.name)
        }
    }

    public func move(_ key: ItemKey, to zone: Zone) {
        edit(.move(key, to: zone))
    }

    public func moveLeft(_ key: ItemKey) {
        edit(.left(key))
    }

    public func moveRight(_ key: ItemKey) {
        edit(.right(key))
    }

    /// Restore (HIDE-22): moves the bar back to the saved layout.
    public func restore() {
        enqueue(.restore)
    }

    /// Keep This Layout (HIDE-22): the bar as it is, read with every zone shown, becomes the saved layout.
    public func keepThisLayout() {
        enqueue(.keep)
    }

    public var diagnostics: LayoutDiagnostics {
        LayoutDiagnostics(
            saved: profiles?.active.map(LayoutCounts.init), lastArrangement: lastArrangement?.description,
            dragsThisSession: dragsThisSession)
    }

    // MARK: - Readings

    /// Takes a reading of the menu bar with HIDE-19's decision on it (D3): clears the unsettled flag when a full reading
    /// matches the saved layout (R4), places new items (R2) and records the reading when the gate allows it (R3).
    public func noteReading(
        _ reading: MenuBarReading, mainMenuBarOnScreen: Bool, decision: LayoutSaveGate.Decision
    ) {
        guard !isArranging, !stopped else { return }
        logFramesOnce(reading)
        guard reading.isFull(mainMenuBarOnScreen: mainMenuBarOnScreen) else { return }
        lastFullReading = reading
        var holds: Set<LayoutSaveGate.HoldReason> =
            switch decision {
            case .record: []
            case .hold(let reasons): reasons
            }
        if isUnsettled, profiles?.active == nil || matchesSaved(reading) {
            resume(profiles?.active == nil ? .noLayout : .matched)
            holds.remove(.recordingPaused)
        }
        guard !isUnsettled else { return }
        let candidates = placementCandidates(in: reading)
        if !candidates.isEmpty, canDrag, holds.isSubset(of: [.unsettled]) {
            if holds.isEmpty {
                // New keys NookBar is not placing now stay unplaced, so that a later session tries again (D1).
                record(
                    reading, unplaced: newKeys(in: reading).filter { !candidates.contains($0) },
                    excluding: Set(candidates))
            }
            enqueue(.place(candidates))
            return
        }
        if holds.isEmpty {
            record(reading, unplaced: newKeys(in: reading))
        }
    }

    /// A Space change: a drag under way is released at its start (HIDE-25).
    public func spaceChanged() {
        dragger.releaseHeld()
    }

    /// Quitting (HIDE-34): no run goes on, and a drag under way is released before NookBar's items go.
    public func stop() {
        stopped = true
        editWait?.cancel()
        editWait = nil
        queue = []
        runner?.cancel()
        dragger.releaseHeld()
        // A run that already moved an item may not come back before NookBar quits, so the flag is written now (R4).
        if isArranging, dragsThisSession > dragsBeforeRun {
            markUnsettled()
        }
    }

    private func observed(_ reading: MenuBarReading) -> Arrangement? {
        try? ArrangementPlanner.read(reading.identities, zonesShown: reading.zonesShown).get()
    }

    private func matchesSaved(_ reading: MenuBarReading) -> Bool {
        guard let saved = profiles?.active?.arrangement else { return true }
        return matches(reading, saved)
    }

    private func matches(_ reading: MenuBarReading, _ target: Arrangement) -> Bool {
        (try? ArrangementPlanner.moves(from: reading.identities, to: target, zonesShown: reading.zonesShown).get())?
            .isEmpty ?? false
    }

    /// The reading's keys the saved layout has never held; none while nothing is saved.
    private func newKeys(in reading: MenuBarReading) -> [ItemKey] {
        guard let saved = profiles?.active, let present = observed(reading) else { return [] }
        return present.allKeys.filter { !saved.arrangement.contains($0) }
    }

    /// New keys and unplaced keys of the reading that NookBar has not tried to place this session.
    private func placementCandidates(in reading: MenuBarReading) -> [ItemKey] {
        guard let saved = profiles?.active, let present = observed(reading) else { return [] }
        return present.allKeys.filter { key in
            (!saved.arrangement.contains(key) || saved.unplaced.contains(key)) && !attempted.contains(key)
        }
    }

    private func record(_ reading: MenuBarReading, unplaced: [ItemKey] = [], excluding: Set<ItemKey> = []) {
        guard var observed = observed(reading) else { return }
        if !excluding.isEmpty {
            observed = observed.removing(excluding)
        }
        let before = profiles?.active?.unplaced.count ?? 0
        save(ProfileSet.recording(observed, unplaced: unplaced, into: profiles, newID: newID()))
        let after = profiles?.active?.unplaced.count ?? 0
        if after > before {
            onEvent?(.unplaced(after - before))
        }
    }

    private func save(_ next: ProfileSet) {
        guard next != profiles else { return }
        let created = profiles?.active == nil
        profiles = next
        store.save(next)
        if let active = next.active {
            onEvent?(.saved(LayoutCounts(active), created: created))
        }
    }

    private func resume(_ cause: LayoutEvent.Resume) {
        guard settings.settings.layoutUnsettled else { return }
        withMutation(keyPath: \.isUnsettled) {
            var changed = settings.settings
            changed.layoutUnsettled = false
            settings.update(changed)
            settings.flush()
        }
        onEvent?(.resumed(cause))
    }

    /// HIDE-22: the flag is written to `settings.json` at once, before the next scan.
    private func markUnsettled() {
        guard !settings.settings.layoutUnsettled else { return }
        withMutation(keyPath: \.isUnsettled) {
            var changed = settings.settings
            changed.layoutUnsettled = true
            settings.update(changed)
            settings.flush()
        }
        onEvent?(.unsettled)
    }

    private func logFramesOnce(_ reading: MenuBarReading) {
        guard !framesLogged, reading.zonesShown, reading.ownItemsFound else { return }
        framesLogged = true
        var frames: [ControlItem: ScreenRect] = [:]
        for (item, identity) in zip(reading.items, reading.identities) {
            if let control = ControlItem(identity) {
                frames[control] = item.reading.frame
            }
        }
        onEvent?(.accessibilityFrames(frames))
    }

    // MARK: - Runs

    /// The edits of an `apply` waiting in the queue.
    private var queuedEdits: [ArrangementEdit] {
        queue.flatMap { job -> [ArrangementEdit] in
            if case .apply(let edits) = job { edits } else { [] }
        }
    }

    private func edit(_ edit: ArrangementEdit) {
        guard !stopped else { return }
        guard canDrag else {
            finish(.settings, .refused(.noAccessibility))
            return
        }
        pendingEdits.append(edit)
        if activity == .idle {
            activity = .waiting
        }
        editWait?.cancel()
        let sleep = sleep
        editWait = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: Self.editQuiet)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.handOverEdits()
        }
    }

    private func handOverEdits() {
        editWait = nil
        guard !pendingEdits.isEmpty else { return }
        let edits = pendingEdits
        pendingEdits = []
        if let index = queue.firstIndex(where: { if case .apply = $0 { true } else { false } }),
            case .apply(let queued) = queue[index]
        {
            queue[index] = .apply(queued + edits)
        } else {
            queue.append(.apply(edits))
        }
        startRunner()
    }

    private func enqueue(_ job: ArrangeJob) {
        guard !stopped else { return }
        if case .place(let keys) = job {
            attempted.formUnion(keys)
        }
        guard !queue.contains(job) else { return }
        queue.append(job)
        startRunner()
    }

    private func startRunner() {
        guard runner == nil, !stopped else { return }
        // Every zone is held shown from the moment a run that will show them waits, so that the launch's restore, which
        // comes right after the launch's reading, waits for it (D9, Q10); a run refused first shows nothing (R5.a).
        if let job = queue.first, refusalBeforeShowing(job) == nil {
            holdZones()
        }
        runner = Task { @MainActor [weak self] in
            while let self, !self.queue.isEmpty, !Task.isCancelled {
                let job = self.queue.removeFirst()
                await self.perform(job)
            }
            self?.runnerEnded()
        }
    }

    private func runnerEnded() {
        runner = nil
        if !queue.isEmpty {
            startRunner()
        }
        // The zones go back once the queue is empty, never between two runs.
        if runner == nil {
            if holdsZones {
                holdsZones = false
                zones.endArranging()
            }
            activity = pendingEdits.isEmpty ? .idle : .waiting
        }
    }

    private func holdZones() {
        guard !holdsZones else { return }
        holdsZones = true
        zones.beginArranging()
    }

    private func perform(_ job: ArrangeJob) async {
        if case .apply(let edits) = job {
            runningEdits = edits
        }
        let (result, reading) = await run(job)
        runningEdits = []
        if let reading {
            conclude(job, result, reading)
        }
        finish(job.kind, result)
        if let reading {
            onArranged?(reading)
        }
    }

    private func finish(_ kind: ArrangeJob.Kind, _ result: ArrangeResult) {
        lastArrangement = LastArrangement(kind: kind, result: result)
        onEvent?(.finished(kind, result))
    }

    /// After a run: what it saves, and the unsettled flag (R1, R2, R4).
    private func conclude(_ job: ArrangeJob, _ result: ArrangeResult, _ reading: MenuBarReading) {
        if reading.isFull(mainMenuBarOnScreen: true) {
            lastFullReading = reading
        }
        switch (job, result) {
        case (.apply, .done), (.keep, .done):
            // The user's choice, read in a full reading: saved without the 25 s settle (R1, R4). A last reading that
            // misses apps that did not answer saves the run's target instead, which NookBar built from a full reading,
            // so that a slow app's item keeps its place (R12).
            if let arrangement = reading.isComplete ? observed(reading) : runTarget ?? observed(reading) {
                // The user placed what an Apply's edits name, and every item Keep This Layout keeps: those leave
                // `unplaced`; other new items in an Apply's reading wait to be placed (D1).
                let placed: Set<ItemKey>
                let unplaced: [ItemKey]
                if case .apply(let edits) = job {
                    placed = Set(edits.map(\.key))
                    unplaced = newKeys(in: reading).filter { !placed.contains($0) }
                } else {
                    placed = Set(arrangement.allKeys)
                    unplaced = []
                }
                save(
                    ProfileSet.recording(arrangement, unplaced: unplaced, into: profiles, newID: newID())
                        .updatingActive { $0.unplaced.removeAll { placed.contains($0) } })
            }
            resume(job == .keep ? .kept : .applied)
        case (.place(let keys), .done):
            guard let profiles else { break }
            let zone = newItemZone
            save(
                profiles.updatingActive { profile in
                    profile.arrangement = profile.arrangement.removing(Set(keys)).target(
                        present: keys, newItemZone: zone)
                    profile.unplaced.removeAll { keys.contains($0) }
                })
        case (.restore, .done):
            resume(.restored)
        case (_, .failed(_, let drags)) where drags > 0:
            if let saved = profiles?.active?.arrangement, !matches(reading, saved) {
                markUnsettled()
            }
        default:
            break
        }
    }

    /// One run: refusals that post nothing first, then every zone shown, a settled full reading, the plan, and up to
    /// two passes of drags (D3). Returns the result and the last reading, if it took one.
    private func run(_ job: ArrangeJob) async -> (ArrangeResult, MenuBarReading?) {
        runTarget = nil
        dragsBeforeRun = dragsThisSession
        if let refusal = refusalBeforeShowing(job) {
            return (.refused(refusal), nil)
        }
        holdZones()
        isArranging = true
        activity = .running(job.kind, moved: 0, of: 0)
        defer { isArranging = false }
        guard await waitForZones() else { return (.refused(.zonesProblem), nil) }
        guard var reading = await settledReading() else { return (.refused(.menuBarMoving), nil) }
        if let refusal = refusal(reading) {
            return (.refused(refusal), reading)
        }
        guard let observed = observed(reading) else { return (.refused(.controlsMissing), reading) }
        let target: Arrangement
        switch job {
        case .keep:
            return (.done(drags: 0), reading)
        case .apply(let edits):
            target = observed.applying(edits)
        case .restore:
            target = profiles?.active?.arrangement ?? observed
        case .place(let keys):
            target = observed.removing(Set(keys)).target(present: keys, newItemZone: newItemZone)
        }
        runTarget = target
        var drags = 0
        var dragged: Set<ItemKey> = []
        // The target reached, unless the last reading misses an item the run dragged because its app did not answer:
        // that reading cannot show where the item went (R12).
        func reached(_ reading: MenuBarReading) -> ArrangeResult {
            if !reading.isComplete, !dragged.isSubset(of: Set(self.observed(reading)?.allKeys ?? [])) {
                return .failed(.incompleteReading, drags: drags)
            }
            return .done(drags: drags)
        }
        for pass in 1...2 {
            let plan: [ItemMove]
            switch ArrangementPlanner.moves(from: reading.identities, to: target, zonesShown: reading.zonesShown) {
            case .success(let moves): plan = moves
            case .failure(let refusal): return (outcome(ArrangeReason(refusal), drags), reading)
            }
            onEvent?(.planned(job.kind, moves: plan.count, pass: pass))
            guard !plan.isEmpty else { return (reached(reading), reading) }
            for (index, move) in plan.enumerated() {
                // `stop()` cancelled the run, as when NookBar quits: no further drag (HIDE-34).
                guard !Task.isCancelled else { return (outcome(.interrupted, drags), reading) }
                activity = .running(job.kind, moved: index, of: plan.count)
                guard zones.canArrange else { return (outcome(.zonesProblem, drags), reading) }
                if ItemDrag.landed(move, in: reading) {
                    continue
                }
                if let block = await safety() {
                    return (outcome(.blocked(block), drags), reading)
                }
                guard let points = ItemDrag.points(for: move, in: reading, ownSpans: zones.ownSpans),
                    MenuBarGeometry.menuBarContains(quartz: points.start, displays: displays()),
                    MenuBarGeometry.menuBarContains(quartz: points.end, displays: displays())
                else { return (outcome(.notFound, drags), reading) }
                do {
                    try await performDrag(dragger, points, pace: pass == 1 ? .quick : .held)
                } catch DragError.mouseInUse {
                    return (outcome(.blocked(.mouseInUse), drags), reading)
                } catch {
                    drags += 1
                    dragsThisSession += 1
                    return (.failed(.interrupted, drags: drags), await read() ?? reading)
                }
                drags += 1
                dragsThisSession += 1
                dragged.insert(move.item)
                let (after, landed) = await landing(move)
                if let after {
                    reading = after
                }
                guard landed else { break }
            }
            if let settled = await settledReading() {
                reading = settled
            }
        }
        if matches(reading, target) {
            return (reached(reading), reading)
        }
        return (outcome(.notReached, drags), reading)
    }

    /// What refuses `job` before any zone shows and posts nothing: no leave to drag, nothing to restore, NookBar's items
    /// not ready, or a drag check that does not pass (R5.a).
    private func refusalBeforeShowing(_ job: ArrangeJob) -> ArrangeReason? {
        if job.drags, !canDrag { return .noAccessibility }
        if job == .restore, profiles?.active == nil { return .noLayout }
        guard zones.canArrange else { return .zonesProblem }
        if job.drags, let block = DragSafety.block(conditions.conditions()), !block.passes {
            return .blocked(block)
        }
        return nil
    }

    private func outcome(_ reason: ArrangeReason, _ drags: Int) -> ArrangeResult {
        drags == 0 ? .refused(reason) : .failed(reason, drags: drags)
    }

    /// Why a reading taken for a run cannot be planned from: every zone not shown, incomplete, or NookBar's items
    /// missing or out of order.
    private func refusal(_ reading: MenuBarReading) -> ArrangeReason? {
        guard reading.zonesShown else { return .zonesProblem }
        guard reading.isComplete else { return .incompleteReading }
        guard reading.ownItemsFound else { return .controlsMissing }
        if case .failure(let refusal) = ArrangementPlanner.read(reading.identities, zonesShown: true) {
            return ArrangeReason(refusal)
        }
        return nil
    }

    private func waitForZones() async -> Bool {
        var waited = Duration.zero
        while !zones.everyZoneShown {
            guard waited < Self.showWait else { return false }
            try? await pause(sleep, for: .milliseconds(50))
            waited += .milliseconds(50)
        }
        return true
    }

    /// A reading now, every zone shown both when it began and when it came back as far as NookBar knows.
    private func read() async -> MenuBarReading? {
        let shownAtStart = zones.everyZoneShown
        guard let scan = try? await performScan(scanner, apps.scanTargets()) else { return nil }
        return MenuBarReading(
            scan: scan, readAt: now(), readDate: date(), zonesShown: shownAtStart && zones.everyZoneShown)
    }

    /// Two readings `settleGap` apart whose items and frames agree within `frameTolerance`; nil after `settleTries`.
    private func settledReading() async -> MenuBarReading? {
        var last = await read()
        for _ in 0..<Self.settleTries {
            try? await pause(sleep, for: Self.settleGap)
            guard let next = await read() else { continue }
            if let previous = last, Self.agree(previous, next) {
                return next
            }
            last = next
        }
        return nil
    }

    private static func agree(_ first: MenuBarReading, _ second: MenuBarReading) -> Bool {
        first.identities == second.identities
            && zip(first.items, second.items).allSatisfy { one, other in
                abs(one.reading.frame.minX - other.reading.frame.minX) <= frameTolerance
                    && abs(one.reading.frame.width - other.reading.frame.width) <= frameTolerance
            }
    }

    /// Readings every `landingGap` after a drag until `move` landed, for `landingLimit` at most.
    private func landing(_ move: ItemMove) async -> (MenuBarReading?, Bool) {
        var waited = Duration.zero
        var last: MenuBarReading?
        while waited < Self.landingLimit, !Task.isCancelled {
            try? await pause(sleep, for: Self.landingGap)
            waited += Self.landingGap
            guard let reading = await read() else { continue }
            last = reading
            if ItemDrag.landed(move, in: reading) {
                return (reading, true)
            }
        }
        return (last, false)
    }

    /// The drag check (R5): nil to go on, or the block that stays; a menu or a mouse in use is waited for.
    private func safety() async -> DragBlock? {
        var waited = Duration.zero
        while let block = DragSafety.block(conditions.conditions()) {
            guard block.passes, waited < DragSafety.waitLimit else { return block }
            try? await pause(sleep, for: Self.safetyGap)
            waited += Self.safetyGap
        }
        return nil
    }
}

extension LayoutController: ItemMoving {}

/// A scan off the main actor, so that the run comes back to it after the `await` (as `pause` does).
@concurrent
nonisolated func performScan(_ scanner: any ScannerConnecting, _ targets: [ScanTarget]) async throws -> MenuBarScan {
    try await scanner.scan(targets)
}

/// A drag off the main actor, so that the run comes back to it after the `await` (as `pause` does).
@concurrent
nonisolated func performDrag(_ dragger: any ItemDragging, _ points: DragPoints, pace: DragPace) async throws {
    try await dragger.drag(from: points.start, to: points.end, pace: pace)
}
