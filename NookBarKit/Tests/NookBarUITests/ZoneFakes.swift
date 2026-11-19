import Foundation
import NookBarCore

@testable import NookBarUI

/// A menu bar that lays NookBar's items out right to left as macOS 27.2 did on this Mac (S0 G1, the 2026-11-08 trials):
/// each item takes its length plus 16 pt; an item made later lands left of the ones before, at x 0 until placed; an item
/// longer than `cap` is dropped, keeping its old x with its new width and taking no room; an item that would reach left
/// of `boundary` (the app menus) does not fit, and is not drawn, with every item on its left.
final class FakeMenuBar {
    var rightEdge = 2038.0
    var boundary = 396.0
    var cap = 1200.0
    var screenWidth = 2560.0
    /// Whether new items wait for `placePending()` before AppKit places them.
    var placesLater = false
    /// Items `placePending()` leaves unplaced, as AppKit may leave an item that does not fit.
    var holds: Set<ControlItem> = []
    /// The items left to right.
    private(set) var items: [FakeStatusItem] = []
    /// For each item made, whether every item made before it was placed by then.
    private(set) var madeAfterPlacement: [Bool] = []
    private(set) var made: [ControlItem] = []

    /// The icon, made first.
    func makeIcon() -> FakeStatusItem {
        make(.icon, length: 24)
    }

    func make(_ control: ControlItem, length: Double = 0) -> FakeStatusItem {
        madeAfterPlacement.append(items.allSatisfy(\.placed))
        made.append(control)
        let item = FakeStatusItem(control, bar: self)
        item.lengthValue = length
        item.placed = !placesLater
        items.insert(item, at: 0)
        layout()
        return item
    }

    func placePending() {
        for item in items where !item.placed && !holds.contains(item.control) {
            item.placed = true
        }
        layout()
    }

    /// Moves `item` to `index`, left to right, as a ⌘-drag would.
    func move(_ item: FakeStatusItem, to index: Int) {
        items.removeAll { $0 === item }
        items.insert(item, at: index)
        layout()
    }

    func remove(_ item: FakeStatusItem) {
        items.removeAll { $0 === item }
        layout()
    }

    /// Puts `control`'s window at `x`, drawn, as AppKit reported NookBar's windows while macOS still slid them to their
    /// places, tens of milliseconds after their lengths changed and one after another (slice 6's T10, finding 31); the
    /// next `layout()` puts every window where it belongs.
    func slide(_ control: ControlItem, toX x: Double) {
        guard let item = item(control) else { return }
        item.frame = ScreenRect(x: x, y: 1408, width: item.frame.width, height: 33)
        item.drawn = true
        item.onChange?()
    }

    func item(_ control: ControlItem) -> FakeStatusItem? {
        items.first { $0.control == control }
    }

    func layout() {
        var x = rightEdge
        var overflowing = false
        for item in items.reversed() {
            let before = (item.frame.minX, item.drawn)
            defer {
                if item.frame.minX != before.0 || item.drawn != before.1 {
                    item.onChange?()
                }
            }
            guard item.visibleValue else { continue }
            guard item.placed else {
                item.frame = ScreenRect(x: 0, y: 1408, width: item.lengthValue + 16, height: 33)
                item.drawn = true
                continue
            }
            let width = item.lengthValue + 16
            if item.lengthValue > cap {
                item.frame = ScreenRect(x: item.frame.minX, y: 1408, width: width, height: 33)
                item.drawn = true
                continue
            }
            if overflowing || x - width < boundary {
                overflowing = true
                item.frame = ScreenRect(x: item.frame.minX, y: 1408, width: width, height: 33)
                item.drawn = false
                continue
            }
            x -= width
            item.frame = ScreenRect(x: x, y: 1408, width: width, height: 33)
            item.drawn = true
        }
    }
}

final class FakeStatusItem: StatusItemHosting {
    let control: ControlItem
    private weak var bar: FakeMenuBar?
    var lengthValue = 0.0
    var visibleValue = true
    var placed = false
    var frame = ScreenRect.zero
    var drawn = false
    private(set) var line: ControlState.Line?
    private(set) var lengths: [Double] = []
    private(set) var removed = false
    /// How many times NookBar set `isVisible`; a test turning the item off sets `visibleValue` instead.
    private(set) var visibilitySets = 0
    var onChange: (() -> Void)?

    init(_ control: ControlItem, bar: FakeMenuBar) {
        self.control = control
        self.bar = bar
    }

    var length: Double {
        get { lengthValue }
        set {
            lengthValue = newValue
            lengths.append(newValue)
            bar?.layout()
        }
    }

    var isVisible: Bool {
        get { visibleValue }
        set {
            visibilitySets += 1
            visibleValue = newValue
            bar?.layout()
        }
    }

    var controlFrame: ControlFrame {
        ControlFrame(frame: frame, drawn: drawn, visible: visibleValue)
    }

    var screenWidth: Double? {
        placed ? bar?.screenWidth : nil
    }

    func setLine(_ line: ControlState.Line?) {
        self.line = line
    }

    var onPress: (() -> Void)?

    /// A plain left press on the item, which reaches `onPress` only while the item draws its arrow, as the real button is
    /// armed only then (R3 of SPEC-FURL-2026-11-19-002).
    func press() {
        guard line == .arrow else { return }
        onPress?()
    }

    func remove() {
        removed = true
        bar?.remove(self)
    }
}

/// A display link the test drives frame by frame.
final class FakeTicker: FrameTicker {
    private var frame: (@MainActor (Double) -> Void)?
    private(set) var starts = 0

    var isRunning: Bool { frame != nil }

    func start(_ frame: @escaping @MainActor (Double) -> Void) {
        starts += 1
        self.frame = frame
    }

    func stop() {
        frame = nil
    }

    func tick(_ time: Double) {
        frame?(time)
    }
}

/// Whether the pointer is in the menu bar and a menu is open, as a test sets them.
final class FakePointer {
    var inMenuBar = false
    /// Whether a mouse button is held, as during a ⌘-drag in the menu bar (R3 of SPEC-FURL-2026-11-19-001).
    var buttonDown = false
    /// How many more reads find the button held before `buttonDown` answers again.
    var heldFor = 0
    private(set) var buttonReads = 0
    /// Called with the count after each read, so that a test can move NookBar's windows while it waits.
    var onRead: ((Int) -> Void)?

    func readButton() -> Bool {
        buttonReads += 1
        onRead?(buttonReads)
        if heldFor > 0 {
            heldFor -= 1
            return true
        }
        return buttonDown
    }
}

extension NookBarSettings {
    /// Settings for zone tests: auto-collapse off unless a test is about it, so that a shown zone stays shown.
    static func zones(zonesAtQuit: ZoneVisibility = .collapsed, autoCollapse: Bool = false) -> NookBarSettings {
        var settings = NookBarSettings.defaults
        settings.menuBar.zonesAtQuit = zonesAtQuit
        settings.menuBar.autoCollapse = autoCollapse
        return settings
    }
}

extension ZonesController {
    /// A controller on `bar`; with `ticker`, changes follow the spring one frame per tick, else Reduce Motion sets them at
    /// once.
    static func fake(
        bar: FakeMenuBar = FakeMenuBar(),
        store: FakeSettingsStore = FakeSettingsStore(.zones()),
        windows: FakeMenuBarWindows = FakeMenuBarWindows(),
        pointer: FakePointer = FakePointer(),
        otherDisplayWidths: [Double] = [],
        uncleanStart: Bool = false,
        time: FakeTime = FakeTime(),
        ticker: FakeTicker? = nil,
        displays: ZoneDisplays? = nil
    ) -> (ZonesController, FakeStatusItem) {
        let icon = bar.makeIcon()
        let controller = ZonesController(
            icon: icon, makeItem: { bar.make($0) }, store: store, windows: windows,
            pointerInMenuBar: { pointer.inMenuBar }, otherDisplayWidths: { otherDisplayWidths },
            reduceMotion: { ticker == nil }, ticker: ticker ?? FakeTicker(), uncleanStart: uncleanStart,
            sleep: { duration in
                try await time.sleep(duration)
                await bar.placePending()
            },
            displays: { displays?.connected ?? [] }, iconDisplay: { displays?.icon },
            missionControlOpen: { windows.readMissionControl() }, mouseButtonDown: { pointer.readButton() })
        return (controller, icon)
    }
}

/// The displays as a test sets them: those plugged in, the main one first, and the one that shows NookBar's icon.
final class ZoneDisplays {
    var connected: [DisplayMetrics]
    var icon: DisplayKey?

    init(_ connected: [DisplayMetrics], icon: DisplayKey? = nil) {
        self.connected = connected
        self.icon = icon ?? connected.first?.key
    }

    /// A made-up display UUID's key.
    static func key(_ uuid: String) -> DisplayKey {
        guard let key = DisplayKey(uuid: uuid) else { preconditionFailure("not a display UUID: \(uuid)") }
        return key
    }

    /// The 2560 pt display A, main, and the 1512 pt built-in display B right of it.
    static let a = key("5A1E0000-0000-4000-8000-00000000000A")
    static let b = key("5A1E0000-0000-4000-8000-00000000000B")
    static let mainA = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410), key: a, name: "Studio")
    static let builtInB = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32,
        auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 1045, width: 663.5, height: 32),
        auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 1045, width: 663.5, height: 32), key: b, name: "Built-in")

    static func both(icon: DisplayKey? = nil) -> ZoneDisplays {
        ZoneDisplays([mainA, builtInB], icon: icon)
    }
}
