import Foundation
import NookBarCore

@testable import NookBarUI

/// A menu bar of other apps' items and NookBar's five, left to right, that NookBar's drags rearrange as macOS 27.2 did
/// in S0 (G2): the dragged item lands beside the item under the drop point, on the side of that item's middle the point
/// is on. NookBar's windows are their length plus 16 pt wide (finding 18), while Accessibility frames the divider 1 pt
/// and the extension 0 pt, as while every zone shows.
nonisolated final class FakeArrangeBar: @unchecked Sendable {
    enum Slot: Equatable {
        case item(String)
        case own(ControlItem)
        case userOwn(OwnItemKind, UUID, width: Double = 24)
    }

    var slots: [Slot]
    /// Every drag is ignored, as when macOS takes it for something else.
    var ignoresDrags = false
    /// When true, tagged drags can move NookBar's own controls too (for control-order repair tests).
    var allowsControlDrags = false
    /// Drags after this many are ignored.
    var acceptedDrags = Int.max
    /// When true, lays slots out right-to-left from `right` with 1 pt trimmed zone controls unless in `untrimmedControls`.
    var trimsControls = false
    var untrimmedControls: Set<ControlItem> = []
    private(set) var drops = 0
    let left = 1700.0
    let right = 2400.0

    init(_ slots: [Slot]) {
        self.slots = slots
    }

    /// x in AH, the always-hidden pair, h in Hidden, the hidden pair, the icon, a and b in Visible.
    static func standard() -> FakeArrangeBar {
        FakeArrangeBar([
            .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"), .own(.hiddenDivider),
            .own(.hiddenExtension), .own(.icon), .item("a"), .item("b"),
        ])
    }

    static func key(_ name: String) -> ItemKey {
        guard let key = ItemKey(text: "com.example." + name) else { preconditionFailure("not an item key: \(name)") }
        return key
    }

    /// How wide a slot is on screen.
    private func width(_ slot: Slot) -> Double {
        switch slot {
        case .item:
            return 24
        case .own(.icon):
            return trimsControls ? 38 : 24
        case .own(let control):
            if trimsControls, !untrimmedControls.contains(control) {
                return 1
            }
            return (control.isExtension || control.isFiller) ? 16 : 17
        case .userOwn(_, _, let width):
            return width
        }
    }

    /// Each slot from its left edge to its right edge, left to right.
    func spans(of slots: [Slot]) -> [(slot: Slot, span: ClosedRange<Double>)] {
        if trimsControls {
            let total = slots.reduce(0.0) { $0 + width($1) }
            var x = right - total
            return slots.map { slot in
                let w = width(slot)
                defer { x += w }
                return (slot, x...(x + w))
            }
        }
        var x = left
        return slots.map { slot in
            defer { x += width(slot) }
            return (slot, x...(x + width(slot)))
        }
    }

    /// NookBar's items as AppKit frames their windows.
    var ownSpans: [ControlItem: ClosedRange<Double>] {
        var result: [ControlItem: ClosedRange<Double>] = [:]
        for (slot, span) in spans(of: slots) {
            if case .own(let control) = slot {
                result[control] = span
            }
        }
        return result
    }

    var userOwnSpans: [ItemKey: ClosedRange<Double>] {
        var result: [ItemKey: ClosedRange<Double>] = [:]
        for (slot, span) in spans(of: slots) {
            if case .userOwn(let kind, let id, _) = slot {
                result[ItemKey.ownItem(kind, id: id)] = span
            }
        }
        return result
    }

    var controlFrames: [ControlItem: ControlFrame] {
        var result: [ControlItem: ControlFrame] = [:]
        for (slot, span) in spans(of: slots) {
            if case .own(let control) = slot {
                result[control] = ControlFrame(
                    frame: ScreenRect(x: span.lowerBound, y: 0, width: span.upperBound - span.lowerBound, height: 24),
                    drawn: true, visible: true)
            }
        }
        return result
    }

    var targets: [ScanTarget] {
        var targets = [ScanTarget(processIdentifier: 1, bundleIdentifier: "com.lucasvu-labs.nookbar", name: "NookBar")]
        for case .item(let name) in slots {
            targets.append(
                ScanTarget(
                    processIdentifier: Int32(targets.count + 1), bundleIdentifier: "com.example." + name,
                    name: "App " + name.uppercased()))
        }
        return targets
    }

    /// The bar as NookBarScanner would read it.
    var scan: MenuBarScan {
        let items = spans(of: slots).map { slot, span -> ScannedItem in
            switch slot {
            case .item(let name):
                return ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: "com.example." + name,
                        frame: ScreenRect(x: span.lowerBound, y: 3.5, width: 24, height: 24)),
                    appName: "App " + name.uppercased())
            case .own(let control):
                let width: Double = control == .icon ? 24 : control.isExtension ? 0 : 1
                return ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: control.identifier,
                        frame: ScreenRect(x: span.lowerBound, y: 3.5, width: width, height: 24)),
                    appName: "NookBar")
            case .userOwn(let kind, let id, let width):
                return ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: kind.identifier(id),
                        frame: ScreenRect(x: span.lowerBound, y: 3.5, width: width, height: 24)),
                    appName: "NookBar")
            }
        }
        return MenuBarScan(
            trusted: true, apps: targets.map { AppScan(target: $0, outcome: .read) }, items: items,
            duration: .milliseconds(30))
    }

    func reading(at instant: ContinuousClock.Instant = .now) -> MenuBarReading {
        MenuBarReading(scan: scan, readAt: instant, readDate: Date(timeIntervalSince1970: 1_800_000_000))
    }

    /// A ⌘-drag from `start` to `end`, as macOS would take it.
    func drop(from start: ScreenPoint, to end: ScreenPoint) {
        drops += 1
        guard !ignoresDrags, drops <= acceptedDrags else { return }
        let laidOut = spans(of: slots)
        guard let dragged = laidOut.firstIndex(where: { $0.span.contains(start.x) }) else { return }
        switch laidOut[dragged].slot {
        case .item, .userOwn: break
        case .own where allowsControlDrags: break
        case .own: return
        }
        let moving = laidOut[dragged].slot
        guard
            let under = laidOut.enumerated().first(where: { index, entry in
                index != dragged && entry.span.contains(end.x)
            })
        else { return }
        let middle = (under.element.span.lowerBound + under.element.span.upperBound) / 2
        var order = slots
        order.remove(at: dragged)
        let anchor = order.firstIndex(of: under.element.slot) ?? 0
        order.insert(moving, at: end.x >= middle ? anchor + 1 : anchor)
        slots = order
    }
}

/// Mission Control as a test opens it: open while the fake clock is before `until` (ADR-FURL-2026-11-13-001). The
/// scanner reads no item meanwhile, as macOS 27.2's readings under it held none of NookBar's (SPEC-FURL-2026-11-18-006).
/// It lives on the main actor with the fake clock; the scanner and the dragger reach it with `await`.
final class FakeMissionControl {
    let time: FakeTime
    var until: ContinuousClock.Instant?
    /// Called with each answer the readings' check gets, so that a test can press Stop while a run waits.
    var onLook: ((Bool) -> Void)?
    private(set) var looks = 0

    init(time: FakeTime) {
        self.time = time
    }

    var isOpen: Bool {
        until.map { time.now() < $0 } ?? false
    }

    func open(for duration: Duration) {
        until = time.now().advanced(by: duration)
    }

    /// The readings' check: counts the look and tells `onLook`.
    func look() -> Bool {
        let open = isOpen
        looks += 1
        onLook?(open)
        return open
    }
}

/// The main display's menu bar as a test hides it, as a full-screen app's Space does: hidden while the fake clock is in
/// one of `spans`, or from a scan to the next look while `hidesDuringScans` is on (SPEC-FURL-2026-11-21-006). The
/// scanner reads no item while it is hidden. It lives on the main actor with the fake clock; the scanner and the dragger
/// reach it with `await`.
final class FakeMainMenuBar {
    let time: FakeTime
    var spans: [Range<ContinuousClock.Instant>] = []
    /// While on, every scan hides the bar until the next look, as a bar that hides again each time NookBar reads it.
    var hidesDuringScans = false
    /// Called with each answer the readings' check gets, so that a test can press Stop while a run waits.
    var onLook: ((Bool) -> Void)?
    private var hiddenByScan = false
    private(set) var looks = 0

    init(time: FakeTime) {
        self.time = time
    }

    var isHidden: Bool {
        hiddenByScan || spans.contains { $0.contains(time.now()) }
    }

    func hide(for duration: Duration) {
        hide(after: .zero, for: duration)
    }

    func hide(after delay: Duration, for duration: Duration) {
        let start = time.now().advanced(by: delay)
        spans.append(start..<start.advanced(by: duration))
    }

    func hideDuringScans() {
        hidesDuringScans = true
    }

    /// Shows the bar from now on.
    func show() {
        spans = []
        hidesDuringScans = false
        hiddenByScan = false
    }

    /// A scan of the bar begins: it hides the bar until the next look while `hidesDuringScans` is on.
    func scanned() {
        if hidesDuringScans {
            hiddenByScan = true
        }
    }

    /// The readings' check: whether the bar is hidden, counted and told to `onLook`. A look ends a scan's hiding.
    func look() -> Bool {
        let hidden = isHidden
        hiddenByScan = false
        looks += 1
        onLook?(hidden)
        return hidden
    }
}

/// NookBarScanner reading the fake bar; a scan fails while `fails` is on.
nonisolated final class FakeBarScanner: ScannerConnecting, @unchecked Sendable {
    let bar: FakeArrangeBar
    var fails = false
    /// After this many scans, the app of this item stops answering in time: its items leave the reading.
    var slowApp: (item: String, afterScans: Int)?
    /// While it is open, every app answers with no item.
    var missionControl: FakeMissionControl?
    /// While it is hidden, every app answers with no item (SPEC-FURL-2026-11-21-006).
    var mainMenuBar: FakeMainMenuBar?
    private(set) var scans = 0

    init(_ bar: FakeArrangeBar) {
        self.bar = bar
    }

    func version() async throws -> String { "1.0 (1)" }

    func scan(_ targets: [ScanTarget]) async throws -> MenuBarScan {
        scans += 1
        if fails {
            throw FakeScanner.Failure()
        }
        var scan = bar.scan
        if let missionControl, await missionControl.isOpen {
            scan.items = []
            return scan
        }
        if let mainMenuBar {
            await mainMenuBar.scanned()
            if await mainMenuBar.isHidden {
                scan.items = []
                return scan
            }
        }
        if let slowApp, scans > slowApp.afterScans {
            let bundle = "com.example." + slowApp.item
            scan.items.removeAll { $0.reading.bundleIdentifier == bundle }
            scan.apps = scan.apps.map { app in
                app.target.bundleIdentifier == bundle ? AppScan(target: app.target, outcome: .timedOut) : app
            }
        }
        return scan
    }
}

final class FakeBarApps: RunningAppsListing {
    let bar: FakeArrangeBar

    init(_ bar: FakeArrangeBar) {
        self.bar = bar
    }

    func scanTargets() -> [ScanTarget] { bar.targets }
}

/// NookBar's drags, played on the fake bar instead of posted.
nonisolated final class FakeDragger: ItemDragging, @unchecked Sendable {
    struct Drag: Equatable {
        var start: ScreenPoint
        var end: ScreenPoint
        var pace: DragPace
    }

    let bar: FakeArrangeBar
    var canPost = true
    /// Thrown by the next drag, as a Space change, an error or the mouse would stop it.
    var nextError: DragError?
    /// Thrown one per drag, first to last, before `nextError`: the dragger's own check before the press finding the
    /// mouse in use at those tries (R1 of SPEC-FURL-2026-11-13-003).
    var errors: [DragError] = []
    /// Thrown by every drag once `errors` and `nextError` are spent, as a hand that never leaves the mouse.
    var everyError: DragError?
    /// While on, a drag waits until `resume()`.
    var holds = false
    /// The drag with this number (1 for the first) waits until `resume()`, as every drag does while `holds` is on.
    var holdsDrag: Int?
    /// Called once a drag has dropped on the fake bar, as when the user swipes into Mission Control right after it.
    var afterDrop: (@Sendable () async -> Void)?
    private(set) var drags: [Drag] = []
    private(set) var releases = 0
    private(set) var waiting = false
    private var gate: CheckedContinuation<Void, Never>?

    init(_ bar: FakeArrangeBar) {
        self.bar = bar
    }

    func drag(from start: ScreenPoint, to end: ScreenPoint, pace: DragPace) async throws {
        drags.append(Drag(start: start, end: end, pace: pace))
        if holds || drags.count == holdsDrag {
            await withCheckedContinuation { continuation in
                gate = continuation
                waiting = true
            }
            waiting = false
        }
        if !errors.isEmpty {
            throw errors.removeFirst()
        }
        if let error = nextError {
            nextError = nil
            throw error
        }
        if let error = everyError {
            throw error
        }
        bar.drop(from: start, to: end)
        await afterDrop?()
    }

    func resume() {
        gate?.resume()
        gate = nil
    }

    func releaseHeld() {
        releases += 1
    }
}

/// NookBar's zones as a run needs them: shown, placed, and AppKit's frames of its items from the fake bar.
final class FakeZoneHolding: ZoneHolding {
    let bar: FakeArrangeBar
    var everyZoneShown = true
    var reflectsBarOrder = false
    private var _canArrange = true
    private var _isOutOfOrder = false
    private(set) var begins = 0
    private(set) var ends = 0
    private(set) var untrimmedHistory: [Set<ControlItem>] = []

    init(_ bar: FakeArrangeBar) {
        self.bar = bar
    }

    var canArrange: Bool {
        get {
            if reflectsBarOrder {
                return ControlCheck.check(bar.controlFrames, visibility: .allShown).placement == .inOrder
            }
            return _canArrange
        }
        set { _canArrange = newValue }
    }

    var isOutOfOrder: Bool {
        get {
            if reflectsBarOrder {
                return ControlCheck.check(bar.controlFrames, visibility: .allShown).placement == .outOfOrder
            }
            return _isOutOfOrder
        }
        set { _isOutOfOrder = newValue }
    }

    var ownSpans: [ControlItem: ClosedRange<Double>] { bar.ownSpans }

    /// Called as a run holds every zone shown, past its refusals before showing.
    var onBeginArranging: (() -> Void)?

    func beginArranging() {
        begins += 1
        everyZoneShown = true
        onBeginArranging?()
    }

    func endArranging() {
        ends += 1
        bar.untrimmedControls = []
    }

    func setUntrimmedControls(_ controls: Set<ControlItem>) {
        let next = controls.subtracting([.icon])
        guard next != bar.untrimmedControls else { return }
        bar.untrimmedControls = next
        untrimmedHistory.append(next)
    }
}

/// What the drag check reads: `current`, or each of `queue` in turn first. The readings' Mission Control and menu bar
/// checks read `missionControl` and `mainMenuBar` apart, so that they take nothing from the queue the drag checks use.
final class FakeDragConditions: DragConditionsReading {
    var onSpaceChange: (() -> Void)?
    var current = DragConditions()
    var queue: [DragConditions] = []
    var missionControl: FakeMissionControl?
    var mainMenuBar: FakeMainMenuBar?
    private(set) var reads = 0

    var missionControlOpen: Bool {
        missionControl?.look() ?? false
    }

    var mainMenuBarOnScreen: Bool {
        !(mainMenuBar?.look() ?? false)
    }

    func conditions() -> DragConditions {
        reads += 1
        return queue.isEmpty ? current : queue.removeFirst()
    }
}

final class FakeLayoutStore: LayoutStoring {
    var profiles: ProfileSet?
    private(set) var saves = 0

    init(_ profiles: ProfileSet? = nil) {
        self.profiles = profiles
    }

    func save(_ profiles: ProfileSet) {
        self.profiles = profiles
        saves += 1
    }
}

/// A layout controller over the fake bar, with everything a test looks at.
struct LayoutRig {
    let bar: FakeArrangeBar
    let scanner: FakeBarScanner
    let dragger: FakeDragger
    let zones: FakeZoneHolding
    let conditions: FakeDragConditions
    let store: FakeLayoutStore
    let settings: FakeSettingsStore
    let time: FakeTime
    /// Closed until a test opens it; the conditions and the scanner read it.
    let missionControl: FakeMissionControl
    /// Shown until a test hides it; the conditions and the scanner read it (SPEC-FURL-2026-11-21-006).
    let mainMenuBar: FakeMainMenuBar
    let controller: LayoutController
    var events: [LayoutEvent] { recorder.events }
    let recorder: EventRecorder

    final class EventRecorder {
        var events: [LayoutEvent] = []
    }

    static let display = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))

    /// The arrangement of the standard bar: x in AH, h in Hidden, a and b in Visible.
    static let standardLayout = Arrangement(
        visible: [FakeArrangeBar.key("a"), FakeArrangeBar.key("b")], hidden: [FakeArrangeBar.key("h")],
        alwaysHidden: [FakeArrangeBar.key("x")])

    /// The ID of the profile `saved` makes, Everyday.
    static let everydayID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5))

    /// `profiles`, when given, is what `profiles.json` holds instead of Everyday with `saved` (slice 8).
    init(
        bar: FakeArrangeBar = .standard(), saved: Arrangement? = LayoutRig.standardLayout,
        profiles: ProfileSet? = nil, settings: NookBarSettings = .defaults, accessibility: Bool = true,
        displays: [DisplayMetrics]? = nil, realTime: Bool = false, recordsDrags: Bool = false,
        unplaced: [ItemKey] = []
    ) {
        self.bar = bar
        scanner = FakeBarScanner(bar)
        dragger = FakeDragger(bar)
        zones = FakeZoneHolding(bar)
        conditions = FakeDragConditions()
        store = FakeLayoutStore(
            profiles
                ?? saved.map {
                    ProfileSet.recording($0, unplaced: unplaced, into: nil, newID: LayoutRig.everydayID)
                })
        self.settings = FakeSettingsStore(settings)
        let time = FakeTime()
        self.time = time
        missionControl = FakeMissionControl(time: time)
        conditions.missionControl = missionControl
        scanner.missionControl = missionControl
        mainMenuBar = FakeMainMenuBar(time: time)
        conditions.mainMenuBar = mainMenuBar
        scanner.mainMenuBar = mainMenuBar
        let shown = displays ?? [Self.display]
        let realSleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        let fakeSleep: @Sendable (Duration) async throws -> Void = { try await time.sleep($0) }
        controller = LayoutController(
            store: store, settings: self.settings, scanner: scanner, apps: FakeBarApps(bar), zones: zones,
            dragger: dragger, conditions: conditions, displays: { shown }, accessibilityGranted: { accessibility },
            now: { time.now() }, date: { Date(timeIntervalSince1970: 1_800_000_000) },
            sleep: realTime ? realSleep : fakeSleep, recordsDrags: recordsDrags)
        let recorder = EventRecorder()
        self.recorder = recorder
        controller.onEvent = { recorder.events.append($0) }
    }

    /// Hands the controller a reading of the bar as it is now, with `decision`; `afterUserDrag` as the reading that
    /// follows the user's ⌘-drag in the menu bar.
    func note(_ decision: LayoutSaveGate.Decision = .record, onScreen: Bool = true, afterUserDrag: Bool = false) {
        controller.noteReading(
            bar.reading(at: time.now()), mainMenuBarOnScreen: onScreen, decision: decision,
            afterUserDrag: afterUserDrag)
    }

    /// The saved layout's arrangement.
    var saved: Arrangement? { store.profiles?.active?.arrangement }

    /// Waits until no run is going on or waiting and `condition` holds, for up to `seconds`.
    @discardableResult
    func settle(seconds: Double = 3, until condition: () -> Bool = { true }) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if controller.activity == .idle, !controller.isArranging, condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return controller.activity == .idle && condition()
    }
}
