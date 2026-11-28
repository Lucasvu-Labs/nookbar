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
    /// Whether NookBar's controls are specifically flagged `.outOfOrder` (auto-repairable via tagged drags).
    var isOutOfOrder: Bool { get }
    /// Each of NookBar's items from its window's left edge to its right edge, as AppKit reports them (finding 18).
    var ownSpans: [ControlItem: ClosedRange<Double>] { get }
    /// Shows every zone until `endArranging()`, keeping what the user asks meanwhile for after.
    func beginArranging()
    func endArranging()
    /// Untrims only `controls` during an active arranging hold (`SPEC-FURL-2026-11-25-001` R3).
    func setUntrimmedControls(_ controls: Set<ControlItem>)
}

extension ZoneHolding {
    public var isOutOfOrder: Bool { false }
    public func setUntrimmedControls(_ controls: Set<ControlItem>) {}
}

/// Who asked for a profile (PROF-02, R2 of slice 8), as the log names it.
public enum ProfileRequestSource: String, Sendable {
    case settings
    case menu
    case shortcut
    case focusFilter = "focus-filter"
    /// A rule's Switch profile (R6 of slice 9): a refusal opens no window, as the Focus filter's does not.
    case rule
    /// AppleScript, Shortcuts or a `nookbar://` link (R5.e of slice 12): a refusal opens no window, since the caller
    /// gets it.
    case automation
}

/// What became of a request for a profile (R2 of slice 8).
public enum ProfileRequestResult: Equatable, Sendable {
    case accepted
    /// No profile has the ID: nothing changes. Not an `ArrangeReason`, whose `notFound` names an item.
    case unknownProfile
    case refused(ArrangeReason)
}

/// What `LayoutController` tells the log (R9, DIAG-03), in case names and numbers only.
public enum LayoutEvent: Equatable, Sendable {
    public enum Resume: String, Sendable {
        case matched
        case noLayout = "no-layout"
        case restored
        case applied
        case kept
        /// A switch reached its profile (slice 8).
        case switched
        /// New Profile saved the bar as a profile (slice 8).
        case created
    }

    case saved(LayoutCounts, created: Bool)
    case planned(ArrangeJob.Kind, moves: Int, pass: Int)
    case finished(ArrangeJob.Kind, ArrangeResult)
    case unsettled
    case resumed(Resume)
    case unplaced(Int)
    /// NookBar's own items as Accessibility frames them in the first reading with every zone shown (Q15).
    case accessibilityFrames([ControlItem: ScreenRect])
    /// A request for a profile and what became of it (R2 of slice 8): never the profile's name.
    case requested(ProfileRequestSource, ProfileRequestResult)
    /// Focus Mode or Clean Setup turned on, or nil once neither is (R6, R7, R10 of slice 8).
    case mode(ProfileMode?)
    /// How long a switch took from its start to its last reading (PROF-02's physical switch).
    case switchTook(milliseconds: Int)
    /// How many of the Visible items checked are under a notch (HIDE-08, R7 of slice 10).
    case notchCheck(under: Int, of: Int)
    /// NookBar does not try to move the items it found under a notch, and why (R2, R7 of slice 10).
    case notchNotMoving(Int, NotchHold)
    /// A reading without NookBar's icon, so no Visible item can be told (Q13 of slice 10).
    case notchNoIcon
    /// Turn Off or Done came while this mode's start still waited, so the start was dropped and nothing ran for either
    /// (R1 of SPEC-FURL-2026-11-13-004).
    case droppedStart(ProfileMode)
    /// A run waited this long for Mission Control to close before it read the bar again (R3 of
    /// SPEC-FURL-2026-11-18-006).
    case waitedForMissionControl(milliseconds: Int)
    /// A run waited this long for the main display's menu bar to show before it read the bar again
    /// (SPEC-FURL-2026-11-21-006).
    case waitedForMenuBar(milliseconds: Int)
    /// A run that moved other apps' items ended with no reading NookBar trusts, so the layout is unsettled
    /// (SPEC-FURL-2026-11-21-006).
    case unsettledUnread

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
        case .resumed(.switched):
            return "Switched profiles; recording resumes"
        case .resumed(.created):
            return "Saved the menu bar as a new profile; recording resumes"
        case .unplaced(let count):
            return "New items recorded as unplaced: \(count)"
        case .accessibilityFrames(let frames):
            let items = ControlItem.allCases.map { control in
                frames[control].map { "\(control.rawValue) at \(Int($0.minX)), \(Int($0.width)) pt" }
                    ?? "\(control.rawValue) not read"
            }
            return "Accessibility frames of NookBar's items: " + items.joined(separator: "; ")
        case .requested(let source, .accepted):
            return "Profile requested (\(source.rawValue)): accepted"
        case .requested(let source, .unknownProfile):
            return "Profile requested (\(source.rawValue)): no profile has that ID"
        case .requested(let source, .refused(let reason)):
            return "Profile requested (\(source.rawValue)): refused: \(reason.name)"
        case .mode(.focusMode?):
            return "Focus Mode is on; no layout is saved until it ends"
        case .mode(.cleanSetup?):
            return "Clean Setup is on; no layout is saved until it ends"
        case .mode(nil):
            return "Focus Mode or Clean Setup ended"
        case .switchTook(let milliseconds):
            return "Switching profiles took \(milliseconds) ms"
        case .notchCheck(let under, let checked):
            return "Notch check: \(under) of \(checked) visible items do not fit right of a notch"
        case .notchNotMoving(let count, let hold):
            return "Notch check: not moving \(count) items: \(hold.rawValue)"
        case .notchNoIcon:
            return "Notch check: no icon in the reading"
        case .droppedStart(let mode):
            return "Dropped \(mode.rawValue) before it started: it was turned off while it waited"
        case .waitedForMissionControl(let milliseconds):
            return "Waited \(milliseconds) ms for Mission Control to close before reading the menu bar"
        case .waitedForMenuBar(let milliseconds):
            return "Waited \(milliseconds) ms for the main menu bar to show before reading it"
        case .unsettledUnread:
            return "Layout marked unsettled: NookBar could not read the menu bar after its drags"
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

    /// How long Settings' edits wait for another before they run (`SPEC-FURL-2026-11-17-002` R2).
    public static let editQuiet: Duration = .milliseconds(900)
    /// How long zones remain open after an arranging batch ends before collapsing smoothly.
    public static let arrangeCloseDelay: Duration = .milliseconds(450)
    /// How long a run waits for every zone to show.
    public static let showWait: Duration = .seconds(2)
    /// Two readings this far apart must agree on the frames, within `frameTolerance`, at most `settleTries` times.
    public static let settleGap: Duration = .milliseconds(300)
    public static let settleTries = 5
    public static let frameTolerance = 1.0
    /// After a drag, a reading every `landingGap` until the item landed, for `landingLimit` at most: Accessibility
    /// showed a dragged item's new place 0.07 to 2.2 s after the release (S0, G2).
    public static let landingGap: Duration = .milliseconds(150)
    public static let firstPassLandingLimit: Duration = .milliseconds(900)
    public static let landingLimit: Duration = .milliseconds(2500)
    /// How often a run asks again while a menu is open or the mouse is in use (R5).
    public static let safetyGap: Duration = .milliseconds(100)
    /// How long one run waits in all for Mission Control to close, and for a run that drags the main display's menu bar to
    /// show, before it stops without a reading it trusts: the owner's swipes kept Mission Control open 1 to 3 s on
    /// 2026-11-16 (R1 of SPEC-FURL-2026-11-18-006, R1 of SPEC-FURL-2026-11-21-006).
    public static let missionControlWait: Duration = .seconds(10)
    /// NookBar repairs its items' order on its own at most `autoRepairLimit` times in `autoRepairWindow`; after that,
    /// Settings' notice and Fix Order are the user's, so that it never fights another app that moves its items (R5 of
    /// SPEC-FURL-2026-11-19-001, review F22).
    public static let autoRepairLimit = 3
    public static let autoRepairWindow: Duration = .seconds(600)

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
    @ObservationIgnored public var onProfilesChanged: ((ProfileSet?) -> Void)?
    @ObservationIgnored public var ownItemSpans: () -> [ItemKey: ClosedRange<Double>] = { [:] }
    @ObservationIgnored public var ownItemInfo: (ItemKey) -> (appName: String, itemName: String?)? = { _ in nil }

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
    /// How much of `missionControlWait` the run in progress has spent waiting for Mission Control to close or the main
    /// menu bar to show, a reading dropped for either counting one `safetyGap` (R1 of SPEC-FURL-2026-11-18-006, R1 of
    /// SPEC-FURL-2026-11-21-006).
    @ObservationIgnored private var readingWaited = Duration.zero
    /// Whether the run in progress waits for a hidden main menu bar too: every run that drags (R1 of
    /// SPEC-FURL-2026-11-21-006); Keep and New Profile read the bar as it is.
    @ObservationIgnored private var waitsForBar = false
    /// The drags of the run in progress that repaired NookBar's own controls, which never flag the layout (INV3 of
    /// SPEC-FURL-2026-11-18-006).
    @ObservationIgnored private var repairDrags = 0
    /// A Debug or measure copy that records its drags instead of posting them (R7), so that Settings says so.
    @ObservationIgnored public let recordsDrags: Bool
    /// The profile a switch moves toward, from the request until its run ends: the last one asked for (R2 of slice 8).
    public private(set) var requestedProfile: UUID?
    /// The profile the switch under way moves to, until its run ends, whatever was asked for meanwhile (R1, R2 of
    /// slice 8): it cannot be deleted then.
    public private(set) var switchingTo: UUID?
    /// The job the runner performs now.
    @ObservationIgnored private var runningJob: ArrangeJob?
    /// Whether the last reading, full or not, held an item known only by its place (PROF-09).
    public private(set) var readingHasTemporaryItems = false
    /// Set by Stop: the run under way posts no more drags (PROF-07).
    @ObservationIgnored private var cancelRequested = false
    /// The arrangement a move back of the locked profile last started from, which is not tried again (R5.c).
    @ObservationIgnored private var moveBackFrom: Arrangement?
    /// When the switch under way started, for the log (PROF-02).
    @ObservationIgnored private var switchStarted: ContinuousClock.Instant?
    /// Set by `stop()`: NookBar quits, so no reading, edit or run starts anything any more (HIDE-34).
    @ObservationIgnored private var stopped = false
    /// Avoids retrying automatic control-order repair repeatedly while macOS keeps controls out of order.
    @ObservationIgnored private var autoRepairAttemptedForOutOfOrder = false
    /// NookBar moved its misplaced filler, or tried to, once since it started (R5 of SPEC-FURL-2026-11-24-004).
    @ObservationIgnored private var fillerRepairAttempted = false
    /// NookBar tried to tuck items stranded between Hidden's extension and the icon since a full reading last showed that
    /// gap with nothing it can move, so it does not try again in the same episode (R1.d of SPEC-FURL-2026-11-28-001).
    @ObservationIgnored private var strandedTuckAttempted = false
    /// The tuck queued on its own and not yet concluded, whose run records the bar it leaves (ADR-FURL-2026-11-26-005).
    @ObservationIgnored private var strandedTuckQueued = false
    /// Items the user ⌘-dragged into the gap between Hidden's extension and the icon this session, which a tuck may move
    /// into Hidden; an item that reached the gap any other way keeps the zone its profile holds (R1, R1.g).
    @ObservationIgnored private var userDroppedInGap: Set<ItemKey> = []
    /// What the gap held in the last complete reading that could judge it, Hidden collapsed or not, so that a ⌘-drag
    /// elsewhere in the bar does not mark items that were already there, as an app that relaunched into the gap leaves
    /// its item (fx-41, review F1).
    @ObservationIgnored private var lastGap: Set<ItemKey> = []
    /// When NookBar tucked stranded items on its own within `autoRepairWindow`: a budget apart from `autoRepairTimes`, so
    /// that tucks never hold back the repair of out-of-order controls (R1 of SPEC-FURL-2026-11-28-001).
    @ObservationIgnored private var tuckTimes: [ContinuousClock.Instant] = []
    /// When NookBar last repaired its items' order on its own, within `autoRepairWindow` (R5 of SPEC-FURL-2026-11-19-001).
    @ObservationIgnored private var autoRepairTimes: [ContinuousClock.Instant] = []
    /// Items NookBar tried to move out from under a notch this session, which it does not try again (R2 of slice 10),
    /// unless the run did not reach its target (R10 of SPEC-FURL-2026-11-20-003).
    @ObservationIgnored private var notchAttempted: Set<ItemKey> = []
    /// How many `notch` runs did not reach their target for each item this session (R10 of SPEC-FURL-2026-11-20-003).
    @ObservationIgnored private var notchFailures: [ItemKey: Int] = [:]
    /// The most `notch` runs an item gets a session when none reaches its target (R10 of SPEC-FURL-2026-11-20-003).
    static let notchRunsPerItem = 3
    /// A `notch` run that moved items and ended with no reading NookBar trusts, as when the main menu bar hid after its
    /// drop, and the profile in use then: tried again while the flag it set stands (R2 of SPEC-FURL-2026-11-21-006,
    /// ADR-FURL-2026-11-21-002). Kept in memory only.
    private struct PendingNotch {
        var keys: [ItemKey]
        var profile: UUID?
        /// Queued or running as a retry, so not queued again until it ends (R2.g).
        var retrying = false
    }
    @ObservationIgnored private var pendingNotch: PendingNotch?
    /// What the last notch check logged, so that it logs again only when the counts change (R7 of slice 10).
    @ObservationIgnored private var notchCounts: (under: Int, checked: Int)?
    /// The reasons logged this session for not moving items from under a notch, and the missing icon (R7).
    @ObservationIgnored private var notchHoldsLogged: Set<NotchHold> = []
    @ObservationIgnored private var notchNoIconLogged = false
    /// The runner holds every zone shown, from a run that will show them until the queue is empty (D9).
    @ObservationIgnored private var holdsZones = false
    /// Cancellable close delay so consecutive drops reuse the open zones (`SPEC-FURL-2026-11-17-002` R3).
    @ObservationIgnored private var zoneRelease: Task<Void, Never>?
    /// Waiters awaiting serialized `.repairControls` completion (e.g. `ClickDelegator`).
    @ObservationIgnored private var repairWaiters: [CheckedContinuation<Bool, Never>] = []
    /// Captures whether the last job ended by cancellation before `perform(_:)` resets `cancelRequested`.
    @ObservationIgnored private var lastRunCancelled = false
    /// Which zone controls the active `arrange` pass currently holds untrimmed (`SPEC-FURL-2026-11-25-001` R3).
    @ObservationIgnored private var activeUntrimmedControls: Set<ControlItem> = []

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

    // MARK: - Profiles (slice 8)

    /// Focus Mode or Clean Setup, while one is on (R6, R7, R10 of slice 8), as `settings.json` keeps it.
    public var mode: ProfileMode? {
        access(keyPath: \.mode)
        return settings.settings.profiles.mode
    }

    /// The mode that is on, or that the run under way or waiting turns on or ends (R6, R7 of slice 8), so that a second
    /// press while Focus Mode starts turns it off instead of starting it again.
    public var comingMode: ProfileMode? {
        for job in ([runningJob].compactMap { $0 } + queue).reversed() {
            switch job {
            case .focusMode: return .focusMode
            case .cleanSetup: return .cleanSetup
            case .restore, .switchTo, .capture: return nil
            case .apply, .keep, .place, .moveBack, .notch, .repairControls: continue
            }
        }
        return mode
    }

    /// Whether the profile in use is locked (PROF-06).
    public var activeIsLocked: Bool {
        profiles?.active?.locked == true
    }

    /// The saved layout of the profile in use, which the zones count Always hidden against (D4 of
    /// SPEC-FURL-2026-11-21-001). Nil without one, while Focus Mode or Clean Setup is on, since a mode moves items
    /// without saving them, and when the layout holds no key (R3.g): every item then counts, as before.
    public var savedArrangement: Arrangement? {
        guard mode == nil, let arrangement = profiles?.active?.arrangement,
            Zone.allCases.contains(where: { !arrangement.keys(in: $0).isEmpty })
        else { return nil }
        return arrangement
    }

    /// Whether NookBar's control items are placed without zone problems (`ZonesController.canArrange`).
    public var zonesCanArrange: Bool { zones.canArrange }

    /// Whether NookBar's controls are specifically flagged `.outOfOrder` (`ZonesController.isOutOfOrder`).
    public var zonesOutOfOrder: Bool { zones.isOutOfOrder }

    /// Why a switch, Focus Mode or Clean Setup is refused now (PROF-09), or nil: no leave to drag, an item known only by
    /// its place in the last reading, or NookBar's own items not ready.
    public var switchBlock: ArrangeReason? {
        if !canDrag { return .noAccessibility }
        if readingHasTemporaryItems { return .temporaryItems }
        if !zones.canArrange, !(zones.isOutOfOrder && canDrag) { return .zonesProblem }
        return nil
    }

    /// Why New Profile is refused now (PROF-09): it reads the bar, so it needs Accessibility but no leave to post.
    private var captureBlock: ArrangeReason? {
        if !accessibilityAllowed { return .noAccessibility }
        if readingHasTemporaryItems { return .temporaryItems }
        if !zones.canArrange { return .zonesProblem }
        return nil
    }

    /// Why Settings may not arrange the profile in use now (R5, R6 of slice 8): it is locked, or a mode is on.
    public var editBlock: ArrangeReason? {
        if activeIsLocked { return .locked }
        if mode != nil { return .modeOn }
        return nil
    }

    /// Asks for the profile `id` (PROF-02, PROF-09): refused with the condition that stops it, or queued as a switch
    /// that replaces one still waiting, so that two runs never overlap. The profile shows as requested at once and is in
    /// use once the switch's last reading matches it.
    @discardableResult
    public func requestProfile(_ id: UUID, source: ProfileRequestSource) -> ProfileRequestResult {
        guard !stopped else { return .refused(.interrupted) }
        let result: ProfileRequestResult
        if profiles?.profile(id) == nil {
            result = .unknownProfile
        } else if let block = switchBlock {
            finish(.profile, .refused(block))
            result = .refused(block)
        } else {
            queue.removeAll { job in
                if case .switchTo = job { true } else { false }
            }
            requestedProfile = id
            result = .accepted
        }
        onEvent?(.requested(source, result))
        if result == .accepted {
            enqueue(.switchTo(id))
        }
        return result
    }

    /// Stop (PROF-07): the run under way posts no more drags and ends `cancelled`; jobs and edits waiting are dropped.
    public func cancel() {
        editWait?.cancel()
        editWait = nil
        cancelZoneRelease()
        pendingEdits = []
        queue = []
        flushRepairWaiters(false)
        requestedProfile = nil
        if runner != nil {
            cancelRequested = true
        } else {
            cancelRequested = false
            if holdsZones {
                holdsZones = false
                zones.endArranging()
            }
            if activity == .waiting {
                activity = .idle
            }
        }
    }

    /// Turns Focus Mode on or off (HIDE-14): on moves the bar to the profile in use with only its list visible; off
    /// applies the profile again, as Restore does.
    @discardableResult
    public func setFocusMode(_ on: Bool) -> ArrangeReason? {
        if on {
            return comingMode == .focusMode ? nil : startMode(.focusMode)
        }
        return comingMode == .focusMode ? endMode(.focusMode) : nil
    }

    /// Clean Setup (HIDE-15): every movable item into Always Hidden until Done.
    @discardableResult
    public func startCleanSetup() -> ArrangeReason? {
        comingMode == .cleanSetup ? nil : startMode(.cleanSetup)
    }

    /// Done (HIDE-15): the profile in use again.
    @discardableResult
    public func endCleanSetup() -> ArrangeReason? {
        comingMode == .cleanSetup ? endMode(.cleanSetup) : nil
    }

    private func startMode(_ mode: ProfileMode) -> ArrangeReason? {
        let job: ArrangeJob = mode == .focusMode ? .focusMode : .cleanSetup
        let refusal = profiles?.active == nil ? .noLayout : switchBlock
        if let refusal {
            finish(job.kind, .refused(refusal))
            return refusal
        }
        enqueue(job)
        return nil
    }

    /// Turn Off or Done for `mode`, which `comingMode` shows as on or coming.
    private func endMode(_ mode: ProfileMode) -> ArrangeReason? {
        // Its start still waits behind another run, so nothing of it ran: dropping it leaves the bar, the mode and the
        // unsettled flag as they were, with no Restore after it (R1 of SPEC-FURL-2026-11-13-004, F8 of slice 8).
        if let start = queue.lastIndex(where: { self.mode(of: $0) == mode }) {
            queue.remove(at: start)
            onEvent?(.droppedStart(mode))
            return nil
        }
        // With no profile in use, as after a crash in a mode and a profiles.json set aside, there is nothing to apply
        // again: the mode just ends (R10 of slice 8).
        if profiles?.active == nil {
            resume(.noLayout)
            return nil
        }
        if let block = switchBlock {
            finish(.restore, .refused(block))
            return block
        }
        enqueue(.restore)
        return nil
    }

    /// New Profile (PROF-01): the bar as it is, read with every zone shown, becomes a profile in use; `draft`'s name is
    /// already checked.
    @discardableResult
    public func newProfile(_ draft: ProfileDraft) -> ArrangeReason? {
        if let block = captureBlock {
            finish(.newProfile, .refused(block))
            return block
        }
        enqueue(.capture(draft))
        return nil
    }

    /// The user's own changes to the profiles (R1, R4, R6 of slice 8): names, symbols, locks, Focus Mode lists,
    /// deletions and imports, written at once. No reading and no run comes this way.
    public func updateProfiles(_ change: (inout ProfileSet) -> Void) {
        guard !stopped else { return }
        var next = profiles ?? ProfileSet(profiles: [])
        change(&next)
        guard next != profiles else { return }
        profiles = next
        store.save(next)
        onProfilesChanged?(next)
        moveBackFrom = nil
    }

    /// Replaces the entire `ProfileSet` synchronously, as on backup import (`SPEC-003` R5).
    public func replaceProfiles(_ next: ProfileSet) {
        guard !stopped else { return }
        cancel()
        attempted = []
        notchAttempted = []
        notchFailures = [:]
        // A notch run left unread belongs to the profiles it ran under (R2.d of SPEC-FURL-2026-11-21-006).
        pendingNotch = nil
        profiles = next
        store.save(next)
        onProfilesChanged?(next)
        moveBackFrom = nil
        guard next.active != nil else { return }
        if lastFullReading.map(matchesSaved) == true {
            return
        }
        if switchBlock == nil, refusalBeforeShowing(.restore) == nil {
            enqueue(.restore)
        } else {
            markUnsettled()
        }
    }

    /// The mode of a job that turns one on.
    private func mode(of job: ArrangeJob) -> ProfileMode? {
        switch job {
        case .focusMode: .focusMode
        case .cleanSetup: .cleanSetup
        default: nil
        }
    }

    /// Focus Mode or Clean Setup is on: saving pauses with `layoutUnsettled`, both written at once, so that a quit or a
    /// crash keeps them (R10 of slice 8).
    private func enterMode(_ mode: ProfileMode) {
        guard settings.settings.profiles.mode != mode || !settings.settings.layoutUnsettled else { return }
        withMutation(keyPath: \.isUnsettled) {
            withMutation(keyPath: \.mode) {
                var changed = settings.settings
                changed.layoutUnsettled = true
                changed.profiles.mode = mode
                settings.update(changed)
                settings.flush()
            }
        }
        onEvent?(.mode(mode))
    }

    /// The mode ends without the bar matching the profile, as after a run that failed: the flag stays.
    private func clearMode() {
        guard settings.settings.profiles.mode != nil else { return }
        withMutation(keyPath: \.mode) {
            var changed = settings.settings
            changed.profiles.mode = nil
            settings.update(changed)
            settings.flush()
        }
        onEvent?(.mode(nil))
    }

    /// Moves the bar back to the locked profile in use when a reading the gate records shows it moved, once for each
    /// arrangement it reads (PROF-06, R5.c).
    private func moveBackIfMoved(_ reading: MenuBarReading) {
        guard let observed = observed(reading) else { return }
        if matchesSaved(reading) {
            moveBackFrom = nil
            return
        }
        guard canDrag, moveBackFrom != observed else { return }
        moveBackFrom = observed
        enqueue(.moveBack)
    }

    /// The last switch waiting in the queue, which is the profile requested once the run under way ends.
    private var queuedSwitch: UUID? {
        queue.compactMap { job -> UUID? in
            if case .switchTo(let id) = job { id } else { nil }
        }.last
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
        withMutation(keyPath: \.mode) {}
    }

    /// The arrangement Settings shows: the last full reading's, with the edits waiting or running applied; nil before a
    /// full reading.
    public var editorArrangement: Arrangement? {
        guard let reading = lastFullReading, let observed = observed(reading) else { return nil }
        return observed.applying(runningEdits + queuedEdits + pendingEdits)
    }

    /// The rows of `zone`: the keys of the last full reading (plus newly created own items in `editorArrangement`),
    /// in the editor's order, with their apps' names. A saved key whose app does not run has no row and keeps its zone (R9).
    public func rows(in zone: Zone) -> [ArrangementRow] {
        guard let reading = lastFullReading, let arrangement = editorArrangement else { return [] }
        return arrangement.keys(in: zone).compactMap { key in
            if let index = reading.identities.firstIndex(where: { $0.arrangementKey == key }) {
                if key.isOwnItem {
                    let info = ownItemInfo(key)
                    return ArrangementRow(key: key, appName: info?.appName ?? "NookBar", itemName: info?.itemName)
                }
                return ArrangementRow(key: key, appName: reading.items[index].appName, itemName: key.name)
            }
            if key.isOwnItem {
                let info = ownItemInfo(key)
                return ArrangementRow(key: key, appName: info?.appName ?? "NookBar", itemName: info?.itemName)
            }
            return nil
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

    /// Prunes a deleted own-item key from pending edits and every profile in `profiles.json` (`SPEC-001` R1.c).
    public func removeOwnItemKey(_ key: ItemKey) {
        guard key.isOwnItem else { return }
        pendingEdits.removeAll { $0.key == key }
        guard profiles != nil else { return }
        updateProfiles { set in
            for index in set.profiles.indices {
                set.profiles[index].arrangement = set.profiles[index].arrangement.removing([key])
                set.profiles[index].unplaced.removeAll { $0 == key }
                set.profiles[index].focusAllowlist.removeAll { $0 == key }
            }
        }
    }

    /// Repairs out-of-order dividers and extensions, and a misplaced filler, using tagged ⌘-drags.
    public func repairControls() {
        guard !stopped else { return }
        // A copy that records its drags runs the repair too: the recorder takes the drags instead of macOS.
        guard canDrag else {
            finish(.repair, .refused(.noAccessibility))
            return
        }
        enqueue(.repairControls)
    }

    public func repairControlsAndWait() async -> Bool {
        guard !stopped else { return false }
        if zones.canArrange { return true }
        guard canDrag, !recordsDrags else {
            finish(.repair, .refused(.noAccessibility))
            return false
        }
        return await withCheckedContinuation { continuation in
            repairWaiters.append(continuation)
            if runningJob != .repairControls, !queue.contains(.repairControls) {
                enqueue(.repairControls)
            }
        }
    }

    private func flushRepairWaiters(_ success: Bool) {
        guard !repairWaiters.isEmpty else { return }
        let waiters = repairWaiters
        repairWaiters.removeAll()
        for waiter in waiters {
            waiter.resume(returning: success)
        }
    }

    /// Restore (HIDE-22): moves the bar back to the saved layout.
    public func restore() {
        // Restore acts as Turn Off or Done while a mode is on, also with no profile to apply (R6, R10 of slice 8).
        if mode != nil, profiles?.active == nil {
            resume(.noLayout)
            return
        }
        enqueue(.restore)
    }

    /// Keep This Layout (HIDE-22): the bar as it is, read with every zone shown, becomes the saved layout; refused at
    /// once while the profile in use is locked or a mode is on (R5, R6 of slice 8).
    public func keepThisLayout() {
        if let block = editBlock {
            finish(.keep, .refused(block))
            return
        }
        enqueue(.keep)
    }

    public var diagnostics: LayoutDiagnostics {
        LayoutDiagnostics(
            saved: profiles?.active.map(LayoutCounts.init), lastArrangement: lastArrangement?.description,
            dragsThisSession: dragsThisSession)
    }

    // MARK: - Readings

    /// Whether NookBar repaired its items' order on its own fewer than `autoRepairLimit` times in the last
    /// `autoRepairWindow` (R5 of SPEC-FURL-2026-11-19-001).
    private func mayRepairOnItsOwn() -> Bool {
        let now = now()
        autoRepairTimes.removeAll { $0.duration(to: now) >= Self.autoRepairWindow }
        return autoRepairTimes.count < Self.autoRepairLimit
    }

    /// Whether NookBar tucked stranded items on its own fewer than `autoRepairLimit` times in the last
    /// `autoRepairWindow`, counted apart from the repairs of out-of-order controls (R1 of SPEC-FURL-2026-11-28-001).
    private func mayTuckOnItsOwn() -> Bool {
        let now = now()
        tuckTimes.removeAll { $0.duration(to: now) >= Self.autoRepairWindow }
        return tuckTimes.count < Self.autoRepairLimit
    }

    /// Notes what the gap between Hidden's extension and the icon holds: the items a user ⌘-drag left there, and the
    /// end of a stranded episode once a full reading shows nothing there that NookBar can move (R1.d).
    private func noteGap(_ stranded: [ItemKey], reading: MenuBarReading, mainMenuBarOnScreen: Bool, afterUserDrag: Bool)
    {
        if afterUserDrag {
            // Only what the drag brought: the items the gap did not hold at the last reading that saw it (fx-41).
            userDroppedInGap.formUnion(Set(stranded).subtracting(lastGap))
        }
        let judged = reading.isComplete && ControlRepair.itemsBetweenHiddenExtensionAndIcon(in: reading) != nil
        guard judged else { return }
        // Any complete reading that sees the gap, a collapsed one included, says what it holds: the gap stays in view
        // while Hidden collapses, so an app scan then sees an item its app's relaunch left there (review F1).
        userDroppedInGap.formIntersection(stranded)
        lastGap = Set(stranded)
        // Only a full reading ends the episode: the tuck needs every zone shown to land (R1.d).
        if stranded.isEmpty, reading.isFull(mainMenuBarOnScreen: mainMenuBarOnScreen) {
            strandedTuckAttempted = false
        }
    }

    /// The items NookBar can move that sit between Hidden's extension and the icon, which stay in view while Hidden
    /// collapses (ADR-FURL-2026-11-26-005); system, locked and temporary items there are left alone (R1.h).
    private func strandedItems(in reading: MenuBarReading) -> [ItemKey] {
        (ControlRepair.itemsBetweenHiddenExtensionAndIcon(in: reading) ?? []).compactMap(\.arrangementKey)
    }

    /// Whether a tuck may move every item in `stranded` into Hidden: each one the user ⌘-dragged there this session, or
    /// one the profile in use keeps in Hidden. A new item is left to placement, which moves it to the zone chosen for
    /// new items (R1, R1.f, R1.g of SPEC-FURL-2026-11-28-001).
    private func mayTuck(_ stranded: [ItemKey]) -> Bool {
        let hidden = Set(profiles?.active?.arrangement.hidden ?? [])
        return stranded.allSatisfy { userDroppedInGap.contains($0) || hidden.contains($0) }
    }

    /// Takes a reading of the menu bar with HIDE-19's decision on it (D3): clears the unsettled flag when a full reading
    /// matches the saved layout (R4), places new items (R2) and records the reading when the gate allows it (R3).
    /// `afterUserDrag` says the reading followed the user's ⌘-drag in the menu bar (`ScanTrigger.userDrag`).
    public func noteReading(
        _ reading: MenuBarReading, mainMenuBarOnScreen: Bool, decision: LayoutSaveGate.Decision,
        afterUserDrag: Bool = false
    ) {
        guard !isArranging, !stopped else { return }
        readingHasTemporaryItems = reading.identities.contains { identity in
            if case .temporary = identity { true } else { false }
        }
        logFramesOnce(reading)
        checkNotch(reading, mainMenuBarOnScreen: mainMenuBarOnScreen)
        let stranded = strandedItems(in: reading)
        noteGap(stranded, reading: reading, mainMenuBarOnScreen: mainMenuBarOnScreen, afterUserDrag: afterUserDrag)
        // A tuck records the bar it leaves, so it waits for a reading HIDE-19 would record: none while the 25 s settle
        // after an item-set change holds, or while items are known only by their place (fx-43, ADR-FURL-2026-11-28-001).
        let recordable =
            switch decision {
            case .record: true
            case .hold: false
            }
        if zones.canArrange {
            autoRepairAttemptedForOutOfOrder = false
        } else if reading.zonesShown, reading.isComplete, reading.ownItemsFound, mainMenuBarOnScreen,
            zones.isOutOfOrder, activity == .idle, runner == nil, canDrag, !recordsDrags,
            !autoRepairAttemptedForOutOfOrder, mayRepairOnItsOwn()
        {
            autoRepairAttemptedForOutOfOrder = true
            autoRepairTimes.append(now())
            enqueue(.repairControls)
            return
        }
        // R5 of SPEC-FURL-2026-11-24-004: the Hidden zone's filler anywhere but right before the hidden extension, as a
        // new item is after an update, is moved there once a session, under the conditions of the repair above. NookBar
        // hides without it meanwhile, so nothing reads out of order.
        if !fillerRepairAttempted, zones.canArrange, reading.zonesShown, reading.isComplete, reading.ownItemsFound,
            mainMenuBarOnScreen, ControlRepair.fillerMisplaced(in: reading), activity == .idle, runner == nil,
            canDrag, !recordsDrags, mayRepairOnItsOwn()
        {
            fillerRepairAttempted = true
            autoRepairTimes.append(now())
            enqueue(.repairControls)
            return
        } else if !strandedTuckAttempted, !stranded.isEmpty, zones.canArrange, reading.zonesShown, reading.isComplete,
            reading.ownItemsFound, mainMenuBarOnScreen, activity == .idle, runner == nil, canDrag, !recordsDrags,
            mode == nil, !isUnsettled, recordable, !activeIsLocked, mayTuck(stranded),
            DragSafety.block(conditions.conditions()) == nil, mayTuckOnItsOwn()
        {
            // R1 of SPEC-FURL-2026-11-28-001: one tuck per stranded episode, on a full reading, while nothing else runs
            // and the pointer, the menus and the layout are at rest; Hidden's pair then moves right of the items.
            strandedTuckAttempted = true
            strandedTuckQueued = true
            tuckTimes.append(now())
            enqueue(.repairControls)
            return
        }
        guard reading.isFull(mainMenuBarOnScreen: mainMenuBarOnScreen) else { return }
        lastFullReading = reading
        var holds: Set<LayoutSaveGate.HoldReason> =
            switch decision {
            case .record: []
            case .hold(let reasons): reasons
            }
        // While a mode is on, only Turn Off, Done, Restore, a switch or New Profile end it (R10 of slice 8).
        if isUnsettled, mode == nil, profiles?.active == nil || matchesSaved(reading) {
            resume(profiles?.active == nil ? .noLayout : .matched)
            holds.remove(.recordingPaused)
        }
        // Never record, move back, or place new items while NookBar's dividers/zones have an active problem (`!zones.canArrange`).
        guard !isUnsettled, mode == nil, zones.canArrange else { return }
        // A locked profile takes nothing from the bar: new items are placed but not recorded (PROF-05, PROF-06).
        let locked = activeIsLocked
        let candidates = placementCandidates(in: reading)
        if !candidates.isEmpty, canDrag, holds.isSubset(of: [.unsettled]) {
            if holds.isEmpty, !locked {
                // New keys NookBar is not placing now stay unplaced, so that a later session tries again (D1).
                record(
                    reading, unplaced: newKeys(in: reading).filter { !candidates.contains($0) },
                    excluding: Set(candidates))
            }
            enqueue(.place(candidates))
            return
        }
        if locked, holds.isSubset(of: [.unsettled]) {
            moveBackIfMoved(reading)
            return
        }
        guard holds.isEmpty else { return }
        record(reading, unplaced: newKeys(in: reading))
    }

    // MARK: - The notch (HIDE-08, slice 10)

    /// Moves the Visible items a reading shows under a display's notch into Hidden, each once a session, with the
    /// setting on (R2): it says how many it found when that changes, and why it does not move them once per reason.
    private func checkNotch(_ reading: MenuBarReading, mainMenuBarOnScreen: Bool) {
        guard settings.settings.menuBar.moveFromNotch, mainMenuBarOnScreen else { return }
        let displays = displays()
        guard MenuBarGeometry.hasNotch(displays) else { return }
        let found = NotchCheck.check(reading, displays: displays)
        guard found.iconFound else {
            if !notchNoIconLogged {
                notchNoIconLogged = true
                onEvent?(.notchNoIcon)
            }
            return
        }
        if notchCounts?.under != found.keys.count || notchCounts?.checked != found.visible {
            notchCounts = (found.keys.count, found.visible)
            onEvent?(.notchCheck(under: found.keys.count, of: found.visible))
        }
        // ADR-FURL-2026-11-21-002: a notch run left unread is tried again while only the flag it set holds moves, and
        // before the items under the notch are counted, since its drop may have put them in Hidden already.
        if notchRetryWaits, var pending = pendingNotch {
            pending.retrying = true
            pendingNotch = pending
            notchAttempted.formUnion(pending.keys)
            enqueue(.notch(pending.keys))
            return
        }
        let keys = found.keys.filter { !notchAttempted.contains($0) }
        guard !keys.isEmpty else { return }
        if let hold = notchHold {
            if notchHoldsLogged.insert(hold).inserted {
                onEvent?(.notchNotMoving(keys.count, hold))
            }
            return
        }
        notchAttempted.formUnion(keys)
        enqueue(.notch(keys))
    }

    /// A `notch` run that did not reach its target, as when NookBar's windows went to another display while it dragged,
    /// does not count as the move of its items: a later reading tries them again, at most `notchRunsPerItem` runs an item
    /// a session (R10 of SPEC-FURL-2026-11-20-003). A run the user stopped still counts, so that Stop stays final for
    /// those items this session (PROF-07, review F8).
    private func noteNotchRun(_ keys: [ItemKey], _ result: ArrangeResult) {
        switch result {
        case .done, .refused(.cancelled), .failed(.cancelled, _): return
        default: break
        }
        guard !cancelRequested else { return }
        for key in keys {
            let failures = notchFailures[key, default: 0] + 1
            notchFailures[key] = failures
            if failures < Self.notchRunsPerItem {
                notchAttempted.remove(key)
            }
        }
    }

    /// After a `notch` run, once `noteNotchRun` counted it (R2 of SPEC-FURL-2026-11-21-006). Two runs are kept, with the
    /// profile in use, while the flag stands and their items have runs left, so that a reading with the bar back tries
    /// them again: a run that dragged and then had no reading it trusts, and a retry that did not finish, refused or
    /// unread or short of its target (R2.g). Stop and quitting end both, as a finished retry does. A run whose drags only
    /// repaired NookBar's own controls set no flag, so it is not kept.
    private func notchRunEnded(_ keys: [ItemKey], _ result: ArrangeResult, read: Bool) {
        let wasRetry = pendingNotch.map { $0.retrying && $0.keys == keys } ?? false
        if wasRetry {
            pendingNotch = nil
        }
        switch result {
        case .done, .refused(.cancelled), .failed(.cancelled, _), .refused(.interrupted), .failed(.interrupted, _):
            return
        case .failed(_, let drags) where !read && drags > 0:
            break
        default:
            guard wasRetry else { return }
        }
        guard isUnsettled, !cancelRequested else { return }
        let open = keys.filter { !notchAttempted.contains($0) }
        guard !open.isEmpty else { return }
        pendingNotch = PendingNotch(keys: open, profile: profiles?.active?.id)
    }

    /// Whether the notch run kept by `notchRunEnded` may be tried again now, by `checkNotch` or after a Space change: not
    /// queued already, the setting on, a display with a notch, only the flag it set holding moves, and the profile it ran
    /// under still in use (R2, R3 of SPEC-FURL-2026-11-21-006).
    private var notchRetryWaits: Bool {
        guard let pending = pendingNotch, !pending.retrying else { return false }
        return settings.settings.menuBar.moveFromNotch && MenuBarGeometry.hasNotch(displays())
            && notchHold == .unsettled && pending.profile == profiles?.active?.id
    }

    /// Why NookBar may not move items out from under a notch now (R2), or nil.
    private var notchHold: NotchHold? {
        if recordsDrags { return .recording }
        if !accessibilityGranted() { return .noAccessibility }
        if !dragger.canPost { return .cannotPost }
        if activeIsLocked { return .locked }
        if mode != nil { return .modeOn }
        if isUnsettled { return .unsettled }
        return nil
    }

    /// Asks for a reading of the menu bar, a `space-changed` scan: wired by `NookBarRuntime` (R3 of
    /// SPEC-FURL-2026-11-21-006).
    @ObservationIgnored public var onWantsReading: (() -> Void)?
    /// The look after the last Space change, while a notch run waits to be tried again (R3 of SPEC-FURL-2026-11-21-006).
    @ObservationIgnored private var spaceLook: Task<Void, Never>?

    /// A Space change: a drag under way is released at its start (HIDE-25). While a notch run left unread waits to be
    /// tried again, NookBar looks once the Space has settled and asks for one reading if the main menu bar shows, since
    /// nothing else may read the bar when it comes back (R3 of SPEC-FURL-2026-11-21-006). A newer change replaces the look.
    public func spaceChanged() {
        dragger.releaseHeld()
        spaceLook?.cancel()
        spaceLook = nil
        guard notchRetryWaits, !stopped else { return }
        spaceLook = Task { [weak self] in
            guard let sleep = self?.sleep else { return }
            try? await pause(sleep, for: DragSafety.spaceSettle)
            guard let self, !Task.isCancelled, !stopped, notchRetryWaits, conditions.mainMenuBarOnScreen else {
                return
            }
            spaceLook = nil
            onWantsReading?()
        }
    }

    /// Quitting (HIDE-34): no run goes on, and a drag under way is released before NookBar's items go.
    public func stop() {
        stopped = true
        requestedProfile = nil
        editWait?.cancel()
        editWait = nil
        cancelZoneRelease()
        cancelRequested = false
        pendingEdits = []
        queue = []
        flushRepairWaiters(false)
        runner?.cancel()
        spaceLook?.cancel()
        spaceLook = nil
        dragger.releaseHeld()
        // A run that already moved an item may not come back before NookBar quits, so the flag is written now (R4), and
        // the log says that the bar was not read after its drags (D2 of SPEC-FURL-2026-11-21-006).
        if isArranging, dragsThisSession > dragsBeforeRun {
            markUnsettled(.unsettledUnread)
        }
        if runner == nil, holdsZones {
            holdsZones = false
            zones.endArranging()
        }
        if activity == .waiting {
            activity = .idle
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

    /// The reading's keys the saved layout has never held; none while nothing is saved. Own items are excluded so
    /// user-created spacers, groups and widgets are never auto-moved to `newItemZone`.
    private func newKeys(in reading: MenuBarReading) -> [ItemKey] {
        guard let saved = profiles?.active, let present = observed(reading) else { return [] }
        return present.allKeys.filter { !$0.isOwnItem && !saved.arrangement.contains($0) }
    }

    /// New keys and unplaced keys of the reading that NookBar has not tried to place this session.
    private func placementCandidates(in reading: MenuBarReading) -> [ItemKey] {
        guard let saved = profiles?.active, let present = observed(reading) else { return [] }
        return present.allKeys.filter { key in
            !key.isOwnItem && (!saved.arrangement.contains(key) || saved.unplaced.contains(key))
                && !attempted.contains(key)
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
        onProfilesChanged?(next)
        if let active = next.active {
            onEvent?(.saved(LayoutCounts(active), created: created))
        }
    }

    private func resume(_ cause: LayoutEvent.Resume) {
        // With the flag gone, no notch run waits to be tried again for it (R2 of SPEC-FURL-2026-11-21-006).
        pendingNotch = nil
        let hadMode = settings.settings.profiles.mode != nil
        guard settings.settings.layoutUnsettled || hadMode else { return }
        withMutation(keyPath: \.isUnsettled) {
            withMutation(keyPath: \.mode) {
                var changed = settings.settings
                changed.layoutUnsettled = false
                changed.profiles.mode = nil
                settings.update(changed)
                settings.flush()
            }
        }
        if hadMode {
            onEvent?(.mode(nil))
        }
        onEvent?(.resumed(cause))
    }

    /// HIDE-22: the flag is written to `settings.json` at once, before the next scan; `event` says why in the log.
    private func markUnsettled(_ event: LayoutEvent = .unsettled) {
        guard !settings.settings.layoutUnsettled else { return }
        withMutation(keyPath: \.isUnsettled) {
            var changed = settings.settings
            changed.layoutUnsettled = true
            settings.update(changed)
            settings.flush()
        }
        onEvent?(event)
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
        // A locked profile, or a mode that is on, takes no arrangement from Settings (R5, R6 of slice 8).
        if let block = editBlock {
            finish(.settings, .refused(block))
            return
        }
        guard canDrag else {
            finish(.settings, .refused(.noAccessibility))
            return
        }
        cancelZoneRelease()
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
        cancelZoneRelease()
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
        cancelZoneRelease()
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

    private func cancelZoneRelease() {
        zoneRelease?.cancel()
        zoneRelease = nil
    }

    private func runnerEnded() {
        runner = nil
        cancelRequested = false
        if !queue.isEmpty {
            startRunner()
        }
        // The zones wait briefly after the queue empties so consecutive UI edits do not bounce the menu bar.
        if runner == nil {
            if holdsZones, pendingEdits.isEmpty, !stopped, !lastRunCancelled {
                activity = .waiting
                let sleep = sleep
                zoneRelease = Task { @MainActor [weak self] in
                    do {
                        try await pause(sleep, for: Self.arrangeCloseDelay)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled, let self, !self.stopped else { return }
                    self.zoneRelease = nil
                    guard self.pendingEdits.isEmpty, self.queue.isEmpty, self.runner == nil, self.holdsZones else {
                        return
                    }
                    self.holdsZones = false
                    self.zones.endArranging()
                    if self.pendingEdits.isEmpty {
                        self.activity = .idle
                    }
                }
                return
            }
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
        lastRunCancelled = false
        runningJob = job
        if case .apply(let edits) = job {
            runningEdits = edits
        }
        if case .switchTo(let id) = job {
            switchingTo = id
            switchStarted = now()
        }
        let (result, reading) = await run(job)
        runningEdits = []
        if let reading {
            conclude(job, result, reading)
        } else if case .notch(let keys) = job {
            // A notch run refused before it showed the zones, or left with no reading it trusts, still counts as one of
            // its items' runs, so that a later reading tries them again (R2 of SPEC-FURL-2026-11-21-006).
            noteNotchRun(keys, result)
        }
        if case .notch(let keys) = job {
            notchRunEnded(keys, result, read: reading != nil)
        }
        if job == .repairControls {
            strandedTuckQueued = false
        }
        runningJob = nil
        finish(job.kind, result)
        if case .switchTo = job {
            switchingTo = nil
            requestedProfile = queuedSwitch
            if let started = switchStarted {
                onEvent?(.switchTook(milliseconds: Int(started.duration(to: now()) / .milliseconds(1))))
            }
            switchStarted = nil
        }
        lastRunCancelled = cancelRequested || result == .refused(.cancelled)
        cancelRequested = false
        if let reading {
            onArranged?(reading)
        }
    }

    private func finish(_ kind: ArrangeJob.Kind, _ result: ArrangeResult) {
        lastArrangement = LastArrangement(kind: kind, result: result)
        onEvent?(.finished(kind, result))
        if kind == .repair, !repairWaiters.isEmpty {
            let ok =
                if case .done = result {
                    zones.canArrange
                } else {
                    false
                }
            flushRepairWaiters(ok)
        }
    }

    /// After a run: what it saves, and the unsettled flag (R1, R2, R4).
    private func conclude(_ job: ArrangeJob, _ result: ArrangeResult, _ reading: MenuBarReading) {
        if reading.isFull(mainMenuBarOnScreen: true) {
            lastFullReading = reading
        }
        if case .notch(let keys) = job {
            noteNotchRun(keys, result)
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
            guard let profiles, !activeIsLocked else { break }
            let zone = newItemZone
            save(
                profiles.updatingActive { profile in
                    profile.arrangement = profile.arrangement.removing(Set(keys)).target(
                        present: keys, newItemZone: zone)
                    profile.unplaced.removeAll { keys.contains($0) }
                })
        case (.notch(let keys), .done):
            // The items stay in Hidden from now on, first in it, as the run put them (R2 of slice 10).
            guard let profiles, !activeIsLocked else { break }
            save(
                profiles.updatingActive { profile in
                    let rest = profile.arrangement.removing(Set(keys))
                    profile.arrangement = Arrangement(
                        visible: rest.visible, hidden: keys + rest.hidden, alwaysHidden: rest.alwaysHidden)
                    profile.unplaced.removeAll { keys.contains($0) }
                })
            // Only the retry of a notch run left unread runs while the flag stands: once its last reading matches the
            // saved layout, which now holds the move, the flag clears (R2 of SPEC-FURL-2026-11-21-006, HIDE-22).
            if isUnsettled, mode == nil, reading.isFull(mainMenuBarOnScreen: true), matchesSaved(reading) {
                resume(.matched)
            }
        case (.restore, .done):
            resume(.restored)
        case (.switchTo(let id), .done(let drags)):
            concludeSwitch(to: id, drags: drags, reading)
        case (.focusMode, .done), (.cleanSetup, .done):
            if let mode = mode(of: job) {
                enterMode(mode)
            }
        case (.repairControls, .done(let drags)) where drags > 0 && strandedTuckQueued:
            // The run's own reading reaches no noteReading (it comes back as `.arranged`): it ends the stranded episode
            // here when it shows the gap empty, so that the next item dragged there is tucked too (fx-42).
            noteGap(strandedItems(in: reading), reading: reading, mainMenuBarOnScreen: true, afterUserDrag: false)
            // A tuck moved the items the user put in the gap, or that the profile keeps in Hidden, into Hidden: the
            // profile in use takes the bar it left, and new items stay unplaced so that placement still moves them to
            // the zone chosen for new items (ADR-FURL-2026-11-26-005, R1.f of SPEC-FURL-2026-11-28-001). A bar that
            // shows an item known only by its place records nothing: the planner reads no layout from it
            // (ADR-FURL-2026-11-28-001).
            if !isUnsettled, mode == nil, !activeIsLocked, profiles?.active != nil,
                reading.isFull(mainMenuBarOnScreen: true)
            {
                record(reading, unplaced: newKeys(in: reading))
            }
        case (.repairControls, .failed):
            break
        case (.capture(let draft), .done):
            guard let arrangement = observed(reading) else { break }
            var next = profiles ?? ProfileSet(profiles: [])
            guard next.profiles.count < ProfileRules.mostProfiles else { break }
            let profile = Profile(id: newID(), name: draft.name, symbol: draft.symbol, arrangement: arrangement)
            next.profiles.append(profile)
            next.activeProfile = profile.id
            save(next)
            resume(.created)
        case (_, .failed(_, let drags)) where drags > 0:
            leftHalfway(reading)
        default:
            break
        }
    }

    /// A run that moved items and did not end where it should (R2 of slice 8, HIDE-22): nothing is saved, a bar that no
    /// longer matches the profile in use is flagged, and a mode left halfway is no mode: the unsettled notice offers
    /// Restore and Keep This Layout.
    private func leftHalfway(_ reading: MenuBarReading) {
        if let saved = profiles?.active?.arrangement, !matches(reading, saved) {
            markUnsettled()
        }
        clearMode()
    }

    /// A run that moved other apps' items and then had no reading it could trust (R1 of SPEC-FURL-2026-11-18-006):
    /// nothing is saved, the layout is unsettled, as `stop()` leaves it when NookBar quits after drags, and a mode left
    /// halfway is no mode (HIDE-22). The log says that the bar could not be read (R1.b of SPEC-FURL-2026-11-21-006). The
    /// next full reading that matches the saved layout clears the flag.
    private func leftUnread() {
        markUnsettled(.unsettledUnread)
        clearMode()
    }

    /// A switch that reached its profile (PROF-07): it is the one in use, it takes the reading unless it is locked, and
    /// the flag and the mode end. A profile deleted while its run went saves nothing (R2, INV2 of slice 8).
    private func concludeSwitch(to id: UUID, drags: Int, _ reading: MenuBarReading) {
        guard var next = profiles, let profile = next.profile(id) else {
            if drags > 0 {
                leftHalfway(reading)
            }
            return
        }
        next.activeProfile = id
        if !profile.locked,
            let arrangement = reading.isComplete ? observed(reading) : runTarget ?? observed(reading)
        {
            next = ProfileSet.recording(arrangement, into: next, newID: newID())
        }
        // The keys the switch placed as new for this profile are not placed again this session (PROF-05).
        attempted.formUnion((runTarget?.allKeys ?? []).filter { !profile.arrangement.contains($0) })
        moveBackFrom = nil
        save(next)
        resume(.switched)
    }

    private enum DragPreparation {
        case skip
        case ready(DragPoints)
        case stop(ArrangeReason)
    }

    private func executeDrag(
        pace: DragPace,
        waited: inout Duration,
        drags: inout Int,
        prepare: () -> DragPreparation,
        beforeDrag: () -> Void = {}
    ) async throws(ReadingWait) -> (ran: Bool, failure: ArrangeResult?, errorReading: MenuBarReading?) {
        while true {
            switch prepare() {
            case .skip:
                return (false, nil, nil)
            case .stop(let reason):
                return (false, outcome(reason, drags), nil)
            case .ready:
                break
            }
            if let block = await safety(waited: &waited) {
                return (false, outcome(.blocked(block), drags), nil)
            }
            let points: DragPoints
            switch prepare() {
            case .skip:
                return (false, nil, nil)
            case .stop(let reason):
                return (false, outcome(reason, drags), nil)
            case .ready(let prepared):
                points = prepared
            }
            beforeDrag()
            do {
                try await performDrag(dragger, points, pace: pace)
                drags += 1
                dragsThisSession += 1
                return (true, nil, nil)
            } catch DragError.mouseInUse {
                guard await waitAfterMouseInUse(waited: &waited) else {
                    return (false, outcome(.blocked(.mouseInUse), drags), nil)
                }
            } catch {
                drags += 1
                dragsThisSession += 1
                // A reading taken under Mission Control after the interrupted drag is not trusted either (R1 of
                // SPEC-FURL-2026-11-18-006): it waits for it to close like any other.
                return (false, .failed(.interrupted, drags: drags), try await read())
            }
        }
    }

    private func repairControlOrder(
        from initial: MenuBarReading, drags: inout Int
    ) async throws(ReadingWait) -> (reading: MenuBarReading, failure: ArrangeResult?) {
        // Drags that move only NookBar's own controls never flag the layout, also when Mission Control stops the run
        // in the middle of them (INV3 of SPEC-FURL-2026-11-18-006).
        let dragsBefore = drags
        defer { repairDrags += drags - dragsBefore }
        var reading = initial
        var lastAttempted: (control: ControlItem, anchor: ControlItem, beforeAnchor: Bool)?
        for _ in 0..<8 {
            guard
                var trackedMove = ControlRepair.nextMove(
                    in: reading, ownSpans: zones.ownSpans, anchorHiddenPairToIcon: true)
            else { break }
            let stepKey = (
                control: trackedMove.control, anchor: trackedMove.anchor, beforeAnchor: trackedMove.beforeAnchor
            )
            let pace: DragPace =
                if let previous = lastAttempted, previous == stepKey {
                    .held
                } else {
                    .snappy
                }
            activity = .running(.repair, moved: drags, of: drags + 1)
            var waited = Duration.zero
            let step = try await executeDrag(
                pace: pace,
                waited: &waited,
                drags: &drags,
                prepare: {
                    guard !Task.isCancelled else { return .stop(.interrupted) }
                    if self.cancelRequested { return .stop(.cancelled) }
                    guard
                        let currentMove = ControlRepair.nextMove(
                            in: reading, ownSpans: self.zones.ownSpans, anchorHiddenPairToIcon: true)
                    else { return .skip }
                    guard MenuBarGeometry.menuBarContains(quartz: currentMove.points.start, displays: self.displays()),
                        MenuBarGeometry.menuBarContains(quartz: currentMove.points.end, displays: self.displays())
                    else { return .stop(.notFound) }
                    trackedMove = currentMove
                    return .ready(currentMove.points)
                })
            if let failure = step.failure {
                return (step.errorReading ?? reading, failure)
            }
            guard step.ran else { break }
            lastAttempted = (
                control: trackedMove.control, anchor: trackedMove.anchor, beforeAnchor: trackedMove.beforeAnchor
            )
            let limit = pace == .snappy ? Self.firstPassLandingLimit : Self.landingLimit
            let (after, _) = try await awaitLanding(limit: limit) { ControlRepair.landed(trackedMove, in: $0) }
            if let after {
                reading = after
            }
        }
        if !zones.canArrange {
            _ = await waitForCanArrange()
        }
        guard zones.canArrange else {
            let result: ArrangeResult =
                drags == 0 ? .refused(.zonesProblem) : .failed(.controlsOutOfOrder, drags: drags)
            return (reading, result)
        }
        autoRepairAttemptedForOutOfOrder = false
        return (reading, nil)
    }

    /// One run: refusals that post nothing first, then every zone shown, a settled full reading, the plan, and up to
    /// two passes of drags (D3). Returns the result and the last reading, if it took one: none when Mission Control kept
    /// the run from a reading it trusts (R1 of SPEC-FURL-2026-11-18-006).
    private func run(_ job: ArrangeJob) async -> (ArrangeResult, MenuBarReading?) {
        runTarget = nil
        dragsBeforeRun = dragsThisSession
        readingWaited = .zero
        waitsForBar = job.drags
        repairDrags = 0
        if let refusal = refusalBeforeShowing(job) {
            return (.refused(refusal), nil)
        }
        holdZones()
        isArranging = true
        activity = .running(job.kind, moved: 0, of: 0)
        defer { isArranging = false }
        guard await waitForZones() else { return (.refused(.zonesProblem), nil) }
        var drags = 0
        do {
            return try await arrange(job, drags: &drags)
        } catch {
            // No reading NookBar trusts shows where the run left the bar (R1 of SPEC-FURL-2026-11-18-006): nothing is
            // concluded from it, and a run that moved other apps' items leaves the layout unsettled (INV3).
            if drags > repairDrags {
                leftUnread()
            }
            return (outcome(error.reason, drags), nil)
        }
    }

    private enum UntrimOutcome {
        case unchanged
        case refreshed(MenuBarReading)
        case failed(ArrangeReason)
    }

    private func resetUntrimmedControls() {
        activeUntrimmedControls = []
        zones.setUntrimmedControls([])
    }

    private func applyUntrimmedControls(
        _ controls: Set<ControlItem>, refreshReading: Bool
    ) async throws(ReadingWait) -> UntrimOutcome {
        let next = controls.intersection(ControlItem.zoneControls)
        guard next != activeUntrimmedControls else { return .unchanged }
        activeUntrimmedControls = next
        zones.setUntrimmedControls(next)
        guard await waitForZones() else { return .failed(.zonesProblem) }
        guard refreshReading else { return .unchanged }
        guard let fresh = try await settledReading() else { return .failed(.menuBarMoving) }
        return .refreshed(fresh)
    }

    /// A run once every zone shows: a settled full reading, a repair of NookBar's controls while they are out of order,
    /// the plan, and up to two passes of drags (D3). Throws when Mission Control keeps it from a reading it trusts.
    private func arrange(
        _ job: ArrangeJob, drags: inout Int
    ) async throws(ReadingWait) -> (ArrangeResult, MenuBarReading?) {
        resetUntrimmedControls()
        defer { resetUntrimmedControls() }
        guard var reading = try await settledReading() else { return (.refused(.menuBarMoving), nil) }
        // Only out-of-order controls or a repair job move NookBar's controls here: a profile switch, Restore or placing
        // plans items in the gap with the rest, never after a tuck of its own (R1.e of SPEC-FURL-2026-11-28-001).
        if reading.zonesShown, reading.isComplete, reading.ownItemsFound,
            zones.isOutOfOrder || job == .repairControls
        {
            guard canDrag else { return (.refused(.noAccessibility), reading) }
            switch try await applyUntrimmedControls(ControlItem.zoneControls, refreshReading: true) {
            case .refreshed(let refreshed):
                reading = refreshed
            case .unchanged:
                break
            case .failed(let reason):
                return (outcome(reason, drags), reading)
            }
            let (repairedReading, failure) = try await repairControlOrder(from: reading, drags: &drags)
            reading = repairedReading
            if let failure {
                return (failure, reading)
            }
            switch try await applyUntrimmedControls([], refreshReading: false) {
            case .refreshed, .unchanged:
                break
            case .failed(let reason):
                return (outcome(reason, drags), reading)
            }
            if case .repairControls = job {
                if let fresh = try await settledReading() {
                    reading = fresh
                }
                return (.done(drags: drags), reading)
            }
            guard let fresh = try await settledReading() else {
                return (.failed(.menuBarMoving, drags: drags), reading)
            }
            reading = fresh
        } else if case .repairControls = job {
            guard reading.zonesShown else { return (.refused(.zonesProblem), reading) }
            guard reading.isComplete else { return (.refused(.incompleteReading), reading) }
            guard reading.ownItemsFound else { return (.refused(.controlsMissing), reading) }
            guard zones.canArrange else { return (.refused(.zonesProblem), reading) }
            return (.done(drags: 0), reading)
        }
        if let refusal = refusal(reading) {
            return (outcome(refusal, drags), reading)
        }
        guard let observed = observed(reading) else { return (outcome(.controlsMissing, drags), reading) }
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
        case .switchTo(let id):
            guard let profile = profiles?.profile(id) else { return (outcome(.noLayout, drags), reading) }
            target = ProfileTargets.switching(
                to: profile, present: observed.allKeys, observed: observed, newItemZone: newItemZone)
        case .focusMode:
            guard let active = profiles?.active else { return (outcome(.noLayout, drags), reading) }
            target = ProfileTargets.focusMode(
                active, present: observed.allKeys, observed: observed, newItemZone: newItemZone)
        case .cleanSetup:
            target = ProfileTargets.cleanSetup(present: observed.allKeys, observed: observed)
        case .moveBack:
            target = profiles?.active?.arrangement ?? observed
        case .notch(let keys):
            target = observed.applying(keys.map { ArrangementEdit.move($0, to: .hidden) })
        case .capture, .repairControls:
            return (.done(drags: drags), reading)
        }
        runTarget = target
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
            let pace: DragPace = pass == 1 ? .snappy : .held
            let plan: [ItemMove]
            switch ArrangementPlanner.moves(from: reading.identities, to: target, zonesShown: reading.zonesShown) {
            case .success(let moves): plan = moves
            case .failure(let refusal): return (outcome(ArrangeReason(refusal), drags), reading)
            }
            onEvent?(.planned(job.kind, moves: plan.count, pass: pass))
            guard !plan.isEmpty else { return (reached(reading), reading) }
            for (index, move) in plan.enumerated() {
                let neededUntrimmed = ItemDrag.untrimmedControls(for: move, in: reading)
                switch try await applyUntrimmedControls(neededUntrimmed, refreshReading: true) {
                case .refreshed(let refreshed):
                    reading = refreshed
                case .unchanged:
                    break
                case .failed(let reason):
                    return (outcome(reason, drags), reading)
                }
                // R5: every wait for a menu or the mouse before this drag, and after the dragger's own check, comes out
                // of one `DragSafety.waitLimit` (R1 of SPEC-FURL-2026-11-13-003).
                var waited = Duration.zero
                activity = .running(job.kind, moved: index, of: plan.count)
                let step = try await executeDrag(
                    pace: pace,
                    waited: &waited,
                    drags: &drags,
                    prepare: {
                        guard !Task.isCancelled else { return .stop(.interrupted) }
                        if self.cancelRequested { return .stop(.cancelled) }
                        guard self.zones.canArrange else { return .stop(.zonesProblem) }
                        if ItemDrag.landed(move, in: reading) { return .skip }
                        guard
                            let points = ItemDrag.points(
                                for: move, in: reading, ownSpans: self.zones.ownSpans,
                                ownItemSpans: self.ownItemSpans()),
                            MenuBarGeometry.menuBarContains(quartz: points.start, displays: self.displays()),
                            MenuBarGeometry.menuBarContains(quartz: points.end, displays: self.displays())
                        else { return .stop(.notFound) }
                        return .ready(points)
                    },
                    beforeDrag: {
                        // Focus Mode and Clean Setup pause saving before their first drag, so that a crash keeps it (R10).
                        if let mode = self.mode(of: job) {
                            self.enterMode(mode)
                        }
                    })
                if let failure = step.failure {
                    return (failure, step.errorReading ?? reading)
                }
                if step.ran {
                    dragged.insert(move.item)
                    let limit = pace == .snappy ? Self.firstPassLandingLimit : Self.landingLimit
                    let (after, landed) = try await awaitLanding(limit: limit) { ItemDrag.landed(move, in: $0) }
                    if let after {
                        reading = after
                    }
                    if !activeUntrimmedControls.isEmpty {
                        switch try await applyUntrimmedControls([], refreshReading: index + 1 < plan.count && landed) {
                        case .refreshed(let refreshed):
                            reading = refreshed
                        case .unchanged:
                            break
                        case .failed(let reason):
                            return (outcome(reason, drags), reading)
                        }
                    }
                    guard landed else { break }
                } else if !activeUntrimmedControls.isEmpty {
                    switch try await applyUntrimmedControls([], refreshReading: index + 1 < plan.count) {
                    case .refreshed(let refreshed):
                        reading = refreshed
                    case .unchanged:
                        break
                    case .failed(let reason):
                        return (outcome(reason, drags), reading)
                    }
                }
            }
            if let settled = try await settledReading() {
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
        switch job {
        case .apply, .keep, .notch:
            if let block = editBlock { return block }
        case .switchTo(let id):
            if profiles?.profile(id) == nil { return .noLayout }
        case .focusMode, .cleanSetup, .moveBack:
            if profiles?.active == nil { return .noLayout }
        case .capture:
            if !accessibilityAllowed { return .noAccessibility }
        case .place, .restore, .repairControls:
            break
        }
        if job.drags, !canDrag { return .noAccessibility }
        if job == .restore, profiles?.active == nil { return .noLayout }
        guard zones.canArrange || (zones.isOutOfOrder && job.drags && canDrag) else { return .zonesProblem }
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

    private func waitForCanArrange() async -> Bool {
        var waited = Duration.zero
        while !zones.canArrange {
            guard waited < Self.showWait else { return false }
            try? await pause(sleep, for: .milliseconds(50))
            waited += .milliseconds(50)
        }
        return true
    }

    /// A reading now, every zone shown both when it began and when it came back as far as NookBar knows, with Mission
    /// Control closed and, for a run that drags, the main display's menu bar on screen at both ends: one taken under
    /// either holds none of NookBar's items and few others (finding 35, the 15:03 run of 2026-11-21), so NookBar waits
    /// and reads again (R1 of SPEC-FURL-2026-11-18-006, R1 of SPEC-FURL-2026-11-21-006). Nil when the scan failed.
    private func read() async throws(ReadingWait) -> MenuBarReading? {
        while true {
            try await waitUntilReadable()
            let shownAtStart = zones.everyZoneShown
            guard let scan = try? await performScan(scanner, apps.scanTargets()) else { return nil }
            // Mission Control opened or the bar hid while the scan ran: this reading is not used, and it counts one step
            // of the run's wait, so that a bar that hides at every reading cannot keep the run reading (R1.f).
            if let block = readingBlock() {
                try checkReadingWait(block)
                readingWaited += Self.safetyGap
                continue
            }
            return MenuBarReading(
                scan: scan, readAt: now(), readDate: date(), zonesShown: shownAtStart && zones.everyZoneShown)
        }
    }

    /// What keeps a reading from being trusted now: a hidden main menu bar for a run that drags, then Mission Control.
    /// Each is looked at once a call.
    private func readingBlock() -> ReadingWait? {
        let missionControl = conditions.missionControlOpen
        if waitsForBar, !conditions.mainMenuBarOnScreen {
            return .menuBarHidden
        }
        return missionControl ? .missionControl : nil
    }

    /// Stop, quitting, or the run's wait spent: each ends the wait for a readable bar, the last with `block`, what blocks
    /// the reading at the last look.
    private func checkReadingWait(_ block: ReadingWait) throws(ReadingWait) {
        if Task.isCancelled { throw ReadingWait.interrupted }
        if cancelRequested { throw ReadingWait.cancelled }
        guard readingWaited < Self.missionControlWait else { throw block }
    }

    /// Waits while Mission Control is open or, for a run that drags, the main display's menu bar is hidden, in `safetyGap`
    /// steps out of the run's one `missionControlWait`, and logs how long once a reading can be trusted (R1, R3 of
    /// SPEC-FURL-2026-11-18-006; R1 of SPEC-FURL-2026-11-21-006). Throws when the wait runs out, or when Stop or quitting
    /// comes during it.
    private func waitUntilReadable() async throws(ReadingWait) {
        guard var block = readingBlock() else { return }
        // Each step counts for what blocked at its start, so that each line tells its own wait (review F2).
        var waited: [ReadingWait: Duration] = [:]
        while true {
            try checkReadingWait(block)
            try? await pause(sleep, for: Self.safetyGap)
            readingWaited += Self.safetyGap
            waited[block, default: .zero] += Self.safetyGap
            guard let next = readingBlock() else { break }
            block = next
        }
        if let time = waited[.missionControl] {
            onEvent?(.waitedForMissionControl(milliseconds: Int(time / .milliseconds(1))))
        }
        if let time = waited[.menuBarHidden] {
            onEvent?(.waitedForMenuBar(milliseconds: Int(time / .milliseconds(1))))
        }
    }

    /// Two readings `settleGap` apart whose items and frames agree within `frameTolerance`; nil after `settleTries`.
    private func settledReading() async throws(ReadingWait) -> MenuBarReading? {
        var last = try await read()
        for _ in 0..<Self.settleTries {
            try? await pause(sleep, for: Self.settleGap)
            guard let next = try await read() else { continue }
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

    /// Readings every `landingGap` after a drag until `isLanded` holds, for `limit` at most.
    private func awaitLanding(
        limit: Duration = LayoutController.landingLimit, until isLanded: (MenuBarReading) -> Bool
    ) async throws(ReadingWait) -> (MenuBarReading?, Bool) {
        var waited = Duration.zero
        var last: MenuBarReading?
        while waited < limit, !Task.isCancelled {
            try? await pause(sleep, for: Self.landingGap)
            waited += Self.landingGap
            guard let reading = try await read() else { continue }
            last = reading
            if isLanded(reading) {
                return (reading, true)
            }
        }
        return (last, false)
    }

    /// The drag check (R5): nil to go on, or the block that stays; a menu or a mouse in use is waited for while the
    /// drag's budget, `waited` so far, is under `DragSafety.waitLimit`.
    private func safety(waited: inout Duration) async -> DragBlock? {
        while let block = DragSafety.block(conditions.conditions()) {
            guard block.passes, waited < DragSafety.waitLimit else { return block }
            try? await pause(sleep, for: Self.safetyGap)
            waited += Self.safetyGap
        }
        return nil
    }

    /// After the dragger's own check found the mouse in use (R1 of SPEC-FURL-2026-11-13-003): `DragSafety.mouseStill`
    /// in `safetyGap` steps out of the drag's budget; false, with no further try, once a step would start at the limit.
    private func waitAfterMouseInUse(waited: inout Duration) async -> Bool {
        var still = Duration.zero
        while still < DragSafety.mouseStill {
            guard waited < DragSafety.waitLimit else { return false }
            try? await pause(sleep, for: Self.safetyGap)
            waited += Self.safetyGap
            still += Self.safetyGap
        }
        return true
    }
}

extension LayoutController: ItemMoving {}

/// Why a run stopped while it waited to read the bar with Mission Control open or the main menu bar hidden (R1 of
/// SPEC-FURL-2026-11-18-006, R1 of SPEC-FURL-2026-11-21-006).
nonisolated private enum ReadingWait: Error {
    /// Mission Control stayed open for the run's `missionControlWait`.
    case missionControl
    /// The main display's menu bar stayed hidden for the run's `missionControlWait`, as in a full-screen app's Space.
    case menuBarHidden
    /// Stop (PROF-07).
    case cancelled
    /// Quitting cancelled the run (HIDE-34).
    case interrupted

    var reason: ArrangeReason {
        switch self {
        case .missionControl: .blocked(.missionControl)
        case .menuBarHidden: .blocked(.menuBarHidden)
        case .cancelled: .cancelled
        case .interrupted: .interrupted
        }
    }
}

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
