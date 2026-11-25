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
    /// While both items of a pair are longer than this, macOS misplaces NookBar's windows on this bar, as the built-in
    /// display read at 11:22:34 on 2026-11-19 with 1080 pt on both (finding 37): the hidden pair drawn and overlapping
    /// left of the icon, and the always-hidden pair drawn inside its span, which reads out of order; nil lays out as
    /// usual. An uneven pair with one item under it was read in order (G11, finding 38).
    var misplacesAbove: Double?
    /// Two geometries the windows alternate between each time `placePending()` runs, so that the width changes after
    /// every setting (R1.d of SPEC-FURL-2026-11-19-003); nil keeps the geometry.
    var flipsWidthOnPlace: (Geometry, Geometry)?
    /// How many more `placePending()` calls flip the width while `flipsWidthOnPlace` is set; nil flips on every one.
    var flipsLeft: Int?
    /// Whether new items wait for `placePending()` before AppKit places them.
    var placesLater = false
    /// Items `placePending()` leaves unplaced, as AppKit may leave an item that does not fit.
    var holds: Set<ControlItem> = []
    /// Items macOS drops whatever their length, as it drops one longer than `cap`: each keeps its old x with its width
    /// and takes no room, so the items around it close up under its window.
    var drops: Set<ControlItem> = []
    /// While true every window reads as not drawn and keeps its frame, as NookBar's windows read under Mission Control,
    /// which covers them and leaves the menu bar on screen (finding 35).
    var covered = false {
        didSet { layout() }
    }
    /// Simulates a macOS build where `_setInternalItemPadding:` responds yet leaves the 16 pt window margin intact (R1.c).
    var leavesWindowsWide = false {
        didSet { layout() }
    }
    var marginTrimmer: any ControlMarginTrimming = UntrimmedControlMargins()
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
        let placement = placements.isEmpty ? Placement() : placements.removeFirst()
        placement.before.forEach { $0() }
        for item in items where !item.placed && !holds.contains(item.control) {
            item.placed = true
        }
        if let (first, second) = flipsWidthOnPlace, flipsLeft.map({ $0 > 0 }) ?? true {
            flipsLeft = flipsLeft.map { $0 - 1 }
            set(screenWidth == first.screenWidth ? second : first)
        }
        layout()
        placement.after.forEach { $0() }
    }

    /// What one coming `placePending()` does before and after its layout.
    private struct Placement {
        var before: [() -> Void] = []
        var after: [() -> Void] = []
    }

    /// The extra steps of the coming `placePending()` calls, the next one first.
    private var placements: [Placement] = []

    private func onPlacement(_ index: Int, beforeLayout: Bool, _ action: @escaping () -> Void) {
        while placements.count <= index { placements.append(Placement()) }
        if beforeLayout {
            placements[index].before.append(action)
        } else {
            placements[index].after.append(action)
        }
    }

    /// Leaves `control`'s window `dx` points off its place when the `index`th coming `placePending()` runs, the next one
    /// by default, once. Before the following `layout()` this reads as macOS still moving it, the way NookBar's windows
    /// read while Control Center moved them to another display at 13:39:42 on 2026-11-19 (R5 of
    /// SPEC-FURL-2026-11-19-005).
    func slideOnNextPlacement(_ control: ControlItem, by dx: Double, at index: Int = 0) {
        onPlacement(index, beforeLayout: false) { [weak self] in
            guard let self, let item = self.item(control) else { return }
            self.slide(control, toX: item.frame.minX + dx)
        }
    }

    /// Takes `control` back to AppKit's placeholder, unplaced and held, when the `index`th coming `placePending()` runs,
    /// before its layout, so that only the check after that call reads it (review F32 of SPEC-FURL-2026-11-19-005).
    func unplaceOnPlacement(_ control: ControlItem, at index: Int) {
        onPlacement(index, beforeLayout: true) { [weak self] in
            guard let self, let item = self.item(control) else { return }
            self.holds.insert(control)
            item.placed = false
        }
    }

    /// A display's menu bar as NookBar's windows see it: the display's width, the right end of NookBar's icon, where
    /// items stop fitting (the app menus or the notch), and the longest item macOS keeps in place.
    struct Geometry: Equatable {
        var screenWidth: Double
        var rightEdge: Double
        var boundary: Double
        var cap: Double
        /// While both items of a pair are longer than this, this bar drops the pair when NookBar's windows are on another
        /// display's bar, so the items on its left come back (G11, finding 38); nil drops no pair.
        var pairLimit: Double?

        /// The 2560 pt LG, the main display, as the bar's defaults.
        static let lg = Geometry(screenWidth: 2560, rightEdge: 2038, boundary: 396, cap: 1200)
        /// The 1512 pt built-in display right of it, NookBar's icon at x 3535 and the notch's right edge at 3408.5, as
        /// on 2026-11-19 (finding 37); macOS keeps no item longer than 900 pt in place there, and drops a pair whose
        /// items both pass about 700 pt (700 kept, 750 dropped).
        static let builtIn = Geometry(screenWidth: 1512, rightEdge: 3575, boundary: 3408.5, cap: 900, pairLimit: 725)
    }

    /// Moves NookBar's windows to `geometry`'s menu bar, as Control Center does when another display's menu bar becomes
    /// the active one, with no display change (finding 37).
    func moveWindows(to geometry: Geometry) {
        set(geometry)
        layout()
    }

    private func set(_ geometry: Geometry) {
        screenWidth = geometry.screenWidth
        rightEdge = geometry.rightEdge
        boundary = geometry.boundary
        cap = geometry.cap
    }

    /// The misplaced reading of 11:22:34 relative to the icon: hidden-divider at the icon's x - 1121, hidden-extension
    /// at - 1096, always-hidden-divider at - 485, always-hidden-extension at - 468, every one drawn.
    private func misplace() {
        guard let icon = item(.icon) else { return }
        let iconX = rightEdge - (icon.lengthValue + 16)
        let offsets: [ControlItem: Double] = [
            .icon: 0, .hiddenExtension: -1096, .hiddenDivider: -1121, .alwaysHiddenDivider: -485,
            .alwaysHiddenExtension: -468,
        ]
        for item in items {
            let before = (item.frame.minX, item.drawn)
            item.frame = ScreenRect(
                x: iconX + (offsets[item.control] ?? 0), y: 1408, width: item.lengthValue + 16, height: 33)
            item.drawn = true
            if item.frame.minX != before.0 || item.drawn != before.1 {
                item.onChange?()
            }
        }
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

    /// The two items of each zone's pair.
    private static let pairs: [[ControlItem]] = [
        [.hiddenDivider, .hiddenExtension], [.alwaysHiddenDivider, .alwaysHiddenExtension],
    ]

    /// Whether the items left of `zone`'s pair are out of view on `geometry`'s bar with the lengths NookBar's items have
    /// now, as on the bar of a display NookBar's windows are not on, which lays the same lengths out in its own room
    /// (finding 38). A 16 pt stand-in for those items sits left of the pair; an item longer than the bar's `cap`, or both
    /// items of a pair longer than its `pairLimit`, take no room there.
    func hides(_ zone: Zone, on geometry: Geometry) -> Bool {
        let members = [ControlItem.divider(of: zone), ControlItem.extensionItem(of: zone)].compactMap { $0 }
        guard let leftIndex = items.firstIndex(where: { members.contains($0.control) }) else { return false }
        func dropped(_ item: FakeStatusItem) -> Bool {
            if item.lengthValue > geometry.cap { return true }
            guard let limit = geometry.pairLimit, let pair = Self.pairs.first(where: { $0.contains(item.control) })
            else { return false }
            return pair.allSatisfy { (self.item($0)?.lengthValue ?? 0) > limit }
        }
        var order: [FakeStatusItem?] = items
        order.insert(nil, at: leftIndex)
        var x = geometry.rightEdge
        var overflowing = false
        for element in order.reversed() {
            guard let item = element else {
                return overflowing || x - 16 < geometry.boundary
            }
            guard item.visibleValue, item.placed, !dropped(item) else { continue }
            let width = item.lengthValue + 16
            if overflowing || x - width < geometry.boundary {
                overflowing = true
                continue
            }
            x -= width
        }
        return false
    }

    func layout() {
        if let limit = misplacesAbove,
            Self.pairs.contains(where: { pair in
                pair.allSatisfy { control in
                    item(control).map { $0.placed && $0.visibleValue && $0.lengthValue > limit } ?? false
                }
            })
        {
            misplace()
            return
        }
        var x = rightEdge
        var overflowing = false
        for item in items.reversed() {
            let before = (item.frame.minX, item.drawn)
            defer {
                if covered {
                    item.drawn = false
                }
                if item.frame.minX != before.0 || item.drawn != before.1 {
                    item.onChange?()
                }
            }
            guard item.visibleValue else { continue }
            let padding = (item.isTrimmed && !leavesWindowsWide) ? 0.0 : 16.0
            let width = item.lengthValue + padding
            item.windowWidthsSeen.append(width)
            guard item.placed else {
                item.frame = ScreenRect(x: 0, y: 1408, width: width, height: 33)
                item.drawn = true
                continue
            }
            if item.lengthValue > cap || drops.contains(item.control) {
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
    private(set) var isTrimmed = false
    private(set) var lengths: [Double] = []
    var windowWidthsSeen: [Double] = []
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

    func setTrimmed(_ trimmed: Bool) {
        guard control != .icon, let bar, bar.marginTrimmer.setTrimmed(trimmed, on: self) else { return }
        guard isTrimmed != trimmed else { return }
        isTrimmed = trimmed
        bar.layout()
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
    /// Settings for zone tests: auto-collapse off unless a test is about it, so that a shown zone stays shown; and Hidden
    /// held where it fits off unless a test is about it, so that the zones stay as each test sets them (INV3 of
    /// SPEC-FURL-2026-11-20-003).
    static func zones(
        zonesAtQuit: ZoneVisibility = .collapsed, autoCollapse: Bool = false, showsHiddenWithRoom: Bool = false,
        dividerLines: Bool = false
    ) -> NookBarSettings {
        var settings = NookBarSettings.defaults
        settings.menuBar.zonesAtQuit = zonesAtQuit
        settings.menuBar.autoCollapse = autoCollapse
        settings.menuBar.showsHiddenWithRoom = showsHiddenWithRoom
        if dividerLines {
            settings.menuBar.dividerLines = true
            settings.menuBar.dividerLinesChosen = true
        }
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
        uncleanStart: Bool = false,
        time: FakeTime = FakeTime(),
        ticker: FakeTicker? = nil,
        displays: ZoneDisplays? = nil,
        marginTrimmer: (any ControlMarginTrimming)? = nil
    ) -> (ZonesController, FakeStatusItem) {
        let trimmer = marginTrimmer ?? bar.marginTrimmer
        bar.marginTrimmer = trimmer
        let icon = bar.makeIcon()
        let controller = ZonesController(
            icon: icon, makeItem: { bar.make($0) }, store: store, windows: windows,
            pointerInMenuBar: { pointer.inMenuBar },
            reduceMotion: { ticker == nil }, ticker: ticker ?? FakeTicker(), uncleanStart: uncleanStart,
            sleep: { duration in
                try await time.sleep(duration)
                await bar.placePending()
            },
            displays: { displays?.connected ?? [] }, iconDisplay: { displays?.icon },
            missionControlOpen: { windows.readMissionControl() }, mouseButtonDown: { pointer.readButton() },
            marginTrimmer: trimmer)
        return (controller, icon)
    }
}

@MainActor
final class FakeMarginTrimmer: ControlMarginTrimming {
    var isAvailable: Bool
    private(set) var calls: [Bool] = []

    init(available: Bool = true) {
        self.isAvailable = available
    }

    @discardableResult
    func setTrimmed(_ trimmed: Bool, on item: AnyObject) -> Bool {
        guard isAvailable else { return false }
        calls.append(trimmed)
        return true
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
