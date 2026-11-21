import AppKit
import Foundation
import NookBarCore

@testable import NookBarUI

/// A full reading for the secondary bar's tests, left to right: x in Always hidden; the always-hidden pair; in Hidden a
/// system item, h1, an item known only by position and h2; the hidden pair; the icon; a and the clock in Visible.
enum BarFixture {
    static let own = "com.lucasvu-labs.nookbar"

    static func key(_ name: String) -> ItemKey {
        guard let key = ItemKey(text: "com.example." + name) else { preconditionFailure(name) }
        return key
    }

    static func item(_ bundle: String?, x: Double, width: Double = 24, identifier: String? = nil, app: String = "App")
        -> ScannedItem
    {
        ScannedItem(
            reading: ItemReading(
                bundleIdentifier: bundle, identifier: identifier,
                frame: ScreenRect(x: x, y: 3, width: width, height: 24)),
            appName: app)
    }

    static func control(_ control: ControlItem, x: Double) -> ScannedItem {
        item(own, x: x, width: control == .icon ? 24 : control.isExtension ? 0 : 1, identifier: control.identifier)
    }

    /// The bar with every zone shown; `hiddenStart` moves Hidden's first item, the system item.
    static func items(hiddenStart: Double = 650) -> [ScannedItem] {
        [
            item("com.example.x", x: hiddenStart - 50, app: "X"),
            control(.alwaysHiddenDivider, x: hiddenStart - 20),
            control(.alwaysHiddenExtension, x: hiddenStart - 10),
            item("com.apple.MenuBarAgent", x: hiddenStart, width: 30),
            item("com.example.h1", x: hiddenStart + 40, width: 22, app: "H1"),
            item(nil, x: hiddenStart + 70),
            item("com.example.h2", x: hiddenStart + 100, width: 30, app: "H2"),
            control(.hiddenDivider, x: hiddenStart + 140),
            control(.hiddenExtension, x: hiddenStart + 150),
            control(.icon, x: hiddenStart + 170),
            item("com.example.a", x: hiddenStart + 200, app: "A"),
            item("com.apple.MenuBarAgent", x: hiddenStart + 240, width: 60),
        ]
    }

    static func scan(_ items: [ScannedItem]) -> MenuBarScan {
        let bundles = Set(items.compactMap(\.reading.bundleIdentifier))
        let apps = bundles.sorted().enumerated().map { index, bundle in
            AppScan(
                target: ScanTarget(processIdentifier: Int32(index + 1), bundleIdentifier: bundle, name: bundle),
                outcome: .read)
        }
        return MenuBarScan(trusted: true, apps: apps, items: items, duration: .milliseconds(30))
    }

    /// The bar with every item named: no item known only by position, so the arrangement can plan moves.
    static func namedReading() -> MenuBarReading {
        reading(items().filter { $0.reading.bundleIdentifier != nil })
    }

    static func reading(_ items: [ScannedItem] = items(), zonesShown: Bool = true) -> MenuBarReading {
        MenuBarReading(
            scan: scan(items), readAt: .now, readDate: Date(timeIntervalSince1970: 1_800_000_000),
            zonesShown: zonesShown)
    }

    /// Hidden collapsed: the hidden pair is long and every item left of it is out of view (finding 23).
    static func collapsedItems() -> [ScannedItem] {
        items().filter { $0.reading.frame.minX >= 790 }
    }

    /// The bar once the Hidden zone shows for a click: h1 in view at x 1500.
    static func leasedItems() -> [ScannedItem] {
        [
            control(.hiddenDivider, x: 1400), control(.hiddenExtension, x: 1410),
            item("com.example.h1", x: 1500, width: 24, app: "H1"), control(.icon, x: 1600),
            item("com.example.a", x: 1630, app: "A"),
        ]
    }

    static let running: Set<String> = ["com.example.x", "com.example.h1", "com.example.h2", "com.example.a", own]

    static var targets: [ScanTarget] {
        running.sorted().enumerated().map { index, bundle in
            ScanTarget(processIdentifier: Int32(index + 1), bundleIdentifier: bundle, name: bundle)
        }
    }

    /// The 2560 pt main display with a 30 pt bar.
    static let main = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))

    static let anchor = BarAnchor(frame: ScreenRect(x: 1980, y: 1410, width: 40, height: 30), display: main)

    /// The 2560 pt main display A and the 1512 pt built-in display B right of it, with their keys (slice 10).
    static let keyA = ZoneDisplays.a
    static let keyB = ZoneDisplays.b
    static let mainA = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410), key: keyA)
    static let builtInB = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32,
        auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 1045, width: 663.5, height: 32),
        auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 1045, width: 663.5, height: 32), key: keyB)
    /// The icon's place on each display's menu bar, as a click there anchors the bar.
    static let anchorA = BarAnchor(frame: ScreenRect(x: 1980, y: 1410, width: 40, height: 30), display: mainA)
    static let anchorB = BarAnchor(frame: ScreenRect(x: 3492, y: 1045, width: 40, height: 32), display: builtInB)

    static func member(_ name: String, zone: Zone = .hidden) -> BarMember {
        BarMember(key: key(name), appName: name.uppercased(), zone: zone, width: 24)
    }
}

/// NookBarScanner for clicks: each scan takes the next of `replies`, the last again once only one is left; the app menus'
/// end is `menusEnd`, or a failure while `menusFails` is on.
final class FakeClickScanner: ScannerConnecting, @unchecked Sendable {
    var replies: [MenuBarScan]
    var menusEnd: Double?
    var menusFails = false
    /// How long the menus' end takes on `time`, as a slow app makes it.
    var menusDelay: Duration = .zero
    var time: FakeTime?
    /// Called before each scan, as the bar changes meanwhile.
    var onScan: (() -> Void)?
    private(set) var scans = 0
    private(set) var menusCalls: [Int32] = []
    /// What a press answers, and the presses asked for (BAR-15).
    var pressOutcome: PressOutcome = .notFound
    private(set) var presses: [(process: Int32, identifier: String?, title: String?, description: String?)] = []

    func press(
        processIdentifier: Int32, identifier: String?, title: String?, description: String?
    ) async throws -> PressOutcome {
        presses.append((processIdentifier, identifier, title, description))
        return pressOutcome
    }

    init(_ replies: [MenuBarScan] = [], menusEnd: Double? = nil) {
        self.replies = replies
        self.menusEnd = menusEnd
    }

    func version() async throws -> String { "1.0 (1)" }

    func scan(_ targets: [ScanTarget]) async throws -> MenuBarScan {
        scans += 1
        onScan?()
        guard !replies.isEmpty else { throw FakeScanner.Failure() }
        return replies.count > 1 ? replies.removeFirst() : replies[0]
    }

    func menusEnd(of processIdentifier: Int32) async throws -> Double? {
        menusCalls.append(processIdentifier)
        if let time, menusDelay > .zero {
            try await time.sleep(menusDelay)
        }
        if menusFails {
            throw FakeScanner.Failure()
        }
        return menusEnd
    }
}

/// The zones as a click needs them: a lease shows its zone at once and settles after `settleChecks` checks; the user's
/// collapse ends every lease.
final class FakeLeases: LeaseHolding {
    var canArrange = true
    var isOutOfOrder = false
    var settleChecks = 0
    /// The user collapses the zones as soon as a lease begins.
    var dropsLeases = false
    private(set) var begun: [Zone] = []
    private(set) var ended = 0
    private var active: Set<UUID> = []
    private var checks = 0
    /// What happens in order, shared with the clicker and the presenter.
    var log: [String]?

    func beginLease(_ zone: Zone) -> UUID {
        let id = UUID()
        begun.append(zone)
        if !dropsLeases {
            active.insert(id)
        }
        log?.append("lease \(zone.rawValue)")
        return id
    }

    func endLease(_ id: UUID) {
        ended += 1
        active.remove(id)
        log?.append("end lease")
    }

    func holdsLease(_ id: UUID) -> Bool {
        active.contains(id)
    }

    func isSettled(showing zone: Zone) -> Bool {
        checks += 1
        return checks > settleChecks
    }

    /// The user collapses the zones, which ends every lease (R4.d).
    func userCollapses() {
        active.removeAll()
    }
}

/// NookBar's clicks, recorded instead of posted.
final class FakeClicker: ItemClicking, @unchecked Sendable {
    struct Click: Equatable {
        var point: ScreenPoint
        var button: ClickButton
    }

    var canPost = true
    var nextError: DragError?
    private(set) var clicks: [Click] = []
    var onClick: (() -> Void)?

    func click(at point: ScreenPoint, button: ClickButton) async throws {
        if let error = nextError {
            nextError = nil
            throw error
        }
        clicks.append(Click(point: point, button: button))
        onClick?()
    }
}

/// The window list as a click watches it: open for the reads after the first `closedBefore` reads, for `openReads`
/// reads, then closed.
final class FakeMenuWindows: MenuBarWindowChecking {
    var mainMenuBarOnScreen = true
    var closedBefore = 0
    var openReads = 0
    private(set) var reads = 0

    var isMenuOpen: Bool {
        reads += 1
        return reads > closedBefore && reads <= closedBefore + openReads
    }
}

/// The bar's window, recorded instead of shown.
final class FakeBarPresenter: BarPresenting {
    var onClick: ((ItemKey, ClickButton) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onDismissRequest: ((SecondaryBarController.CloseReason) -> Void)?
    var onPointerHoverChanged: ((Bool) -> Void)?
    var onToggleAlwaysHidden: (() -> Void)?
    var onSelectGroupFilter: ((UUID?) -> Void)?
    private(set) var presented: [(content: BarContent, anchor: BarAnchor)] = []
    private(set) var dismissals = 0
    var log: [String]?

    func present(_ content: BarContent, anchor: BarAnchor) {
        presented.append((content, anchor))
        log?.append("present")
    }

    func dismiss() {
        dismissals += 1
        log?.append("dismiss")
    }

    var last: BarContent? { presented.last?.content }
}

/// The zones a click on the icon would change, recorded with the display each click came from.
final class FakeZoneClicker: ZoneClicking {
    var visibility = ZoneVisibility.collapsed
    var alwaysHiddenIsEmpty = false
    private(set) var clicks: [IconClick.Action] = []
    private(set) var displays: [DisplayKey?] = []

    func click(_ action: IconClick.Action, from display: DisplayKey?) {
        clicks.append(action)
        displays.append(display)
    }
}

/// Picture captures, recorded; each item gets a 2× picture.
final class FakePictures: ItemPictureCapturing, @unchecked Sendable {
    private(set) var captures: [(frames: [ItemKey: ScreenRect], menuBar: ScreenRect)] = []
    private(set) var captureRequests: [PictureCaptureRequest] = []
    var fails = false
    /// Runs during each capture, as the zones collapsing meanwhile would.
    var during: (() -> Void)?
    /// Optional async delay so tests can observe in-flight launch captures.
    var delay: Duration?

    func capture(_ frames: [ItemKey: ScreenRect], menuBar: ScreenRect) async -> [ItemKey: ItemPicture] {
        captures.append((frames, menuBar))
        during?()
        if let delay {
            try? await Task.sleep(for: delay)
        }
        guard !fails else { return [:] }
        return frames.mapValues { frame in
            ItemPicture(
                png: Data([0x89]), pixelWidth: Int(frame.width * 2), pixelHeight: Int(frame.height * 2),
                pointWidth: frame.width)
        }
    }

    func capture(_ request: PictureCaptureRequest) async -> PictureCaptureResult {
        captureRequests.append(request)
        captures.append((request.items, request.menuBar))
        during?()
        if let delay {
            try? await Task.sleep(for: delay)
        }
        guard !fails else { return PictureCaptureResult() }
        let items = request.items.mapValues { frame in
            ItemPicture(
                png: Data([0x89]), pixelWidth: Int(frame.width * 2), pixelHeight: Int(frame.height * 2),
                pointWidth: frame.width)
        }
        let system = request.system.mapValues { frame in
            ItemPicture(
                png: Data([0x89]), pixelWidth: Int(frame.width * 2), pixelHeight: Int(frame.height * 2),
                pointWidth: frame.width)
        }
        return PictureCaptureResult(items: items, system: system)
    }
}

final class FakeOwnItemsStore: OwnItemsStoring {
    var items: OwnItems
    private(set) var saves = 0

    init(_ items: OwnItems = OwnItems()) {
        self.items = items
    }

    func save(_ items: OwnItems) {
        self.items = items
        saves += 1
    }
}

/// One of the user's status items, recorded instead of shown.
final class FakeOwnItem: OwnStatusItemHosting {
    let kind: OwnItemKind
    let id: UUID
    var onClick: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var anchor: BarAnchor? = BarFixture.anchor
    private(set) var length: Double?
    private(set) var spacerStyle: SpacerStyle = .blank
    private(set) var symbol: String?
    private(set) var title = ""
    private(set) var label = ""
    private(set) var shows = 0
    private(set) var removed: Bool?

    init(_ kind: OwnItemKind, id: UUID) {
        self.kind = kind
        self.id = id
    }

    func show(length: Double?, style: SpacerStyle, symbol: String?, title: String, label: String) {
        self.length = length
        self.spacerStyle = style
        self.symbol = symbol
        self.title = title
        self.label = label
        shows += 1
    }

    /// Whether it left the menu bar, and whether its autosave name was cleared first.
    func remove(clearingPosition: Bool) {
        removed = clearingPosition
    }
}

/// The arrangement's moves, recorded.
final class FakeMover: ItemMoving {
    var canDrag = true
    var accessibilityAllowed = true
    var recordsDrags = false
    var editBlock: ArrangeReason?
    var isArranging = false
    private(set) var moves: [(key: ItemKey, zone: Zone)] = []

    func move(_ key: ItemKey, to zone: Zone) {
        moves.append((key, zone))
    }
}
