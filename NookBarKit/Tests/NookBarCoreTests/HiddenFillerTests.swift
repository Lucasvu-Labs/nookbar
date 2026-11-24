import Foundation
import NookBarCore
import Testing

/// The Hidden zone's filler (SPEC-FURL-2026-11-24-004): how long it is, and how the rules that knew a touching pair
/// take it between the divider and the extension, or do without it. Frames are windows as AppKit reports them: an
/// item's window is its length plus 16 pt. The numbers are the owner's displays on 2026-11-24: a 1200/700 pair, the
/// icon's window at x 2097 on the 2560 pt display.
@Suite("Hidden filler")
struct HiddenFillerTests {
    /// The 2560 × 1440 main display with a 30 pt menu bar, in AppKit's coordinates.
    static let lg = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
    /// The 1512 × 982 built-in display right of it, whose menu bar is 32 pt tall.
    static let builtIn = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 458, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 458, width: 1512, height: 950), safeAreaTop: 32)
    static let spanning = CollapsedPair(
        dividerLength: 1200, extensionLength: 700, narrowestWidth: 1512, widestWidth: 2560)

    /// The icon's window on the main display's bar.
    static func icon(_ x: Double) -> ScreenRect {
        ScreenRect(x: x, y: 1410, width: 38, height: 30)
    }

    // MARK: - R1: the item

    @Test("R1: the filler is NookBar's sixth control, between the hidden divider and the hidden extension")
    func theItem() {
        #expect(
            ControlItem.allCases == [
                .alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenFiller, .hiddenExtension, .icon,
            ])
        #expect(
            ControlItem.creationOrder == [
                .icon, .hiddenExtension, .hiddenFiller, .hiddenDivider, .alwaysHiddenExtension, .alwaysHiddenDivider,
            ])
        #expect(ControlItem.hiddenFiller.identifier == "com.lucasvu-labs.nookbar.hidden-filler")
        #expect(ControlItem.hiddenFiller.zone == .hidden)
        #expect(!ControlItem.hiddenFiller.isExtension)
        #expect(ControlItem.filler(of: .hidden) == .hiddenFiller)
        #expect(ControlItem.filler(of: .alwaysHidden) == nil)
        #expect(
            ControlItem.required == [
                .alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenExtension, .icon,
            ])
    }

    // MARK: - R2: the length

    @Test("R2.a: with the icon's window at x 2097 the filler is 117 pt, which puts the divider's start at 0")
    func lengthOnTheWidest() {
        let displays = [Self.lg, Self.builtIn]
        #expect(HiddenFiller.length(icon: Self.icon(2097), displays: displays, pair: Self.spanning) == 117)
        #expect(
            HiddenFiller.dividerStart(icon: Self.icon(2097), displays: displays, pair: Self.spanning, filler: 0) == 117)
        #expect(
            HiddenFiller.dividerStart(icon: Self.icon(2097), displays: displays, pair: Self.spanning, filler: 117) == 0)
    }

    @Test("R2: the sum alone, as probe G13 uses it: icon x less the three windows and the « slot")
    func theSumAlone() {
        #expect(HiddenFiller.dividerStart(iconX: 2097, dividerLength: 1200, extensionLength: 700, filler: 0) == 117)
        #expect(HiddenFiller.dividerStart(iconX: 2097, dividerLength: 1200, extensionLength: 700, filler: 117) == 0)
        // G13's control K+ of 2026-11-24: a 547 pt extension and an icon at x 1996 put the divider's start at x 169.
        #expect(HiddenFiller.dividerStart(iconX: 1996, dividerLength: 1200, extensionLength: 547, filler: 0) == 169)
    }

    @Test("R2.b: an icon far enough left needs no filler, and one far right stops at 400 pt")
    func floorAndCeiling() {
        let displays = [Self.lg, Self.builtIn]
        #expect(HiddenFiller.length(icon: Self.icon(1970), displays: displays, pair: Self.spanning) == 0)
        #expect(HiddenFiller.length(icon: Self.icon(2500), displays: displays, pair: Self.spanning) == 400)
    }

    @Test("R2.c: with NookBar's windows on the narrower display the filler is 0 pt", .tags(.negative))
    func onTheNarrowerDisplay() {
        let icon = ScreenRect(x: 2560 + 1049, y: 1408, width: 38, height: 32)
        #expect(HiddenFiller.length(icon: icon, displays: [Self.lg, Self.builtIn], pair: Self.spanning) == 0)
        #expect(
            HiddenFiller.dividerStart(icon: icon, displays: [Self.lg, Self.builtIn], pair: Self.spanning, filler: 0)
                == nil)
    }

    @Test("R2.d: one display, or displays of one width, keep the filler at 0 pt", .tags(.negative))
    func oneWidth() {
        let even = CollapsedPair.even(1080, width: 2560)
        #expect(HiddenFiller.length(icon: Self.icon(2350), displays: [Self.lg], pair: even) == 0)
        let twin = DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 2560, height: 1410))
        #expect(HiddenFiller.length(icon: Self.icon(2350), displays: [Self.lg, twin], pair: even) == 0)
        #expect(HiddenFiller.length(icon: Self.icon(2350), displays: [], pair: even) == 0)
    }

    @Test("R2.e: x counts from the left edge of the display that holds the icon, wherever that display starts")
    func widestNotAtZero() {
        let macBookLeft = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 458, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 0, y: 458, width: 1512, height: 950), safeAreaTop: 32)
        let lgRight = DisplayMetrics(
            frame: ScreenRect(x: 1512, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 1512, y: 0, width: 2560, height: 1410))
        let icon = ScreenRect(x: 3609, y: 1410, width: 38, height: 30)
        #expect(HiddenFiller.length(icon: icon, displays: [macBookLeft, lgRight], pair: Self.spanning) == 117)
    }

    @Test("R2.f: the log names the length and the icon's x from its display's left edge, in whole points")
    func logLine() {
        let onTheLG = HiddenFiller.iconX(Self.icon(2097), displays: [Self.lg, Self.builtIn])
        #expect(HiddenFiller.logLine(length: 117, iconX: onTheLG) == "Filler: 117 pt for an icon at x 2097")
        let lgRight = DisplayMetrics(
            frame: ScreenRect(x: 1512, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 1512, y: 0, width: 2560, height: 1410))
        let icon = ScreenRect(x: 3609.4, y: 1410, width: 38, height: 30)
        let shifted = HiddenFiller.iconX(icon, displays: [lgRight])
        #expect(HiddenFiller.logLine(length: 117, iconX: shifted) == "Filler: 117 pt for an icon at x 2097")
    }

    // MARK: - R3: the band

    @Test("R3.a: the filler keeps its length while the divider's start stays within 40 pt of 0")
    func keptInsideTheBand() {
        let displays = [Self.lg, Self.builtIn]
        #expect(HiddenFiller.next(current: 117, icon: Self.icon(2120), displays: displays, pair: Self.spanning) == 117)
        #expect(HiddenFiller.next(current: 117, icon: Self.icon(2137), displays: displays, pair: Self.spanning) == 117)
        #expect(HiddenFiller.next(current: 117, icon: Self.icon(2057), displays: displays, pair: Self.spanning) == 117)
    }

    @Test("R3.b: past the band the filler takes the length for where the icon is now")
    func changedOutsideTheBand() {
        let displays = [Self.lg, Self.builtIn]
        #expect(HiddenFiller.next(current: 117, icon: Self.icon(2150), displays: displays, pair: Self.spanning) == 170)
        #expect(HiddenFiller.next(current: 117, icon: Self.icon(2050), displays: displays, pair: Self.spanning) == 70)
        // At its floor an icon further left changes nothing; on the narrower display the filler goes.
        #expect(HiddenFiller.next(current: 0, icon: Self.icon(1900), displays: displays, pair: Self.spanning) == 0)
        let narrower = ScreenRect(x: 2560 + 1049, y: 1408, width: 38, height: 32)
        #expect(HiddenFiller.next(current: 117, icon: narrower, displays: displays, pair: Self.spanning) == 0)
    }

    @Test("R3.c: a collapsed Hidden gives the filler its length, and a shown Hidden takes it back to 0 pt")
    func layoutStates() {
        func filler(_ visibility: ZoneVisibility) -> ControlState? {
            ZoneLayout.states(
                visibility: visibility, collapsed: Self.spanning, lines: true, alwaysHiddenHasItems: true,
                fillerLength: 117)[.hiddenFiller]
        }
        #expect(filler(.collapsed) == ControlState(length: 117))
        #expect(filler(.allShown) == ControlState(length: 0))
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        #expect(filler(hiddenShown) == ControlState(length: 0))
        #expect(
            ZoneLayout.states(
                visibility: .collapsed, collapsed: Self.spanning, lines: true, alwaysHiddenHasItems: true)[
                    .hiddenFiller]
                == ControlState(length: 0))
    }

    // MARK: - R4, R6: the order check

    private func frame(_ x: Double, _ width: Double, drawn: Bool = true, visible: Bool = true) -> ControlFrame {
        ControlFrame(frame: ScreenRect(x: x, y: 1408, width: width, height: 33), drawn: drawn, visible: visible)
    }

    /// Every zone shown, the five items edge to edge as before the filler.
    private var shownFive: [ControlItem: ControlFrame] {
        [
            .alwaysHiddenDivider: frame(1932, 17), .alwaysHiddenExtension: frame(1949, 16),
            .hiddenDivider: frame(1965, 17), .hiddenExtension: frame(1982, 16), .icon: frame(1998, 40),
        ]
    }

    /// Every zone shown with the filler in place: divider, filler, extension, icon, edge to edge.
    private var shownSix: [ControlItem: ControlFrame] {
        [
            .alwaysHiddenDivider: frame(1932, 17), .alwaysHiddenExtension: frame(1949, 16),
            .hiddenDivider: frame(1965, 17), .hiddenFiller: frame(1982, 16), .hiddenExtension: frame(1998, 16),
            .icon: frame(2014, 40),
        ]
    }

    /// Hidden collapsed with a 117 pt filler: the extension against the icon, the filler against the extension, and the
    /// divider out of view.
    private var collapsedSix: [ControlItem: ControlFrame] {
        [
            .alwaysHiddenDivider: frame(1932, 17, drawn: false), .alwaysHiddenExtension: frame(1949, 16, drawn: false),
            .hiddenDivider: frame(32, 1216, drawn: false), .hiddenFiller: frame(1248, 133),
            .hiddenExtension: frame(1381, 716), .icon: frame(2097, 40),
        ]
    }

    @Test("R6.a: divider, filler and extension edge to edge read in order, the filler in place")
    func chainInOrder() {
        #expect(
            ControlCheck.check(shownSix, visibility: .allShown)
                == ControlCheck.Report(placement: .inOrder, fillerInPlace: true))
        #expect(
            ControlCheck.check(collapsedSix, visibility: .collapsed)
                == ControlCheck.Report(placement: .inOrder, fillerInPlace: true))
    }

    @Test("R6.b: another item between the divider and the filler is out of order, as a split pair is", .tags(.negative))
    func chainSplit() {
        var frames = shownSix
        frames[.hiddenFiller] = frame(2006, 16)
        frames[.hiddenExtension] = frame(2022, 16)
        frames[.icon] = frame(2038, 40)
        #expect(ControlCheck.check(frames, visibility: .allShown).placement == .outOfOrder)
        // The same item between the filler and the extension leaves the filler out and the pair split.
        var behind = shownSix
        behind[.hiddenExtension] = frame(2022, 16)
        behind[.icon] = frame(2038, 40)
        let report = ControlCheck.check(behind, visibility: .allShown)
        #expect(report.placement == .outOfOrder)
        #expect(!report.fillerInPlace)
    }

    @Test("R4: a pair the other way round, the filler on its extension's left, still reads in order", .tags(.negative))
    func reversedPairWithFiller() {
        // Extension, divider and icon edge to edge, as HIDE-31 allows, with the filler against the extension's left
        // edge: the pair touches, so the filler must not make it read as split.
        let frames: [ControlItem: ControlFrame] = [
            .alwaysHiddenDivider: frame(1916, 17), .alwaysHiddenExtension: frame(1933, 16),
            .hiddenFiller: frame(1949, 16), .hiddenExtension: frame(1965, 16), .hiddenDivider: frame(1981, 17),
            .icon: frame(1998, 40),
        ]
        #expect(ControlCheck.check(frames, visibility: .allShown).placement == .inOrder)
        #expect(ControlCheck.touching(.hidden, in: frames))
    }

    @Test(
        "R4.e: the filler between a pair's two items splits no pair, whichever pair, whichever way round",
        .tags(.negative))
    func fillerInsideAPair() {
        // Between the always-hidden divider and its extension, where macOS may put a new item.
        let inAlwaysHidden: [ControlItem: ControlFrame] = [
            .alwaysHiddenDivider: frame(1916, 17), .hiddenFiller: frame(1933, 16),
            .alwaysHiddenExtension: frame(1949, 16), .hiddenDivider: frame(1965, 17), .hiddenExtension: frame(1982, 16),
            .icon: frame(1998, 40),
        ]
        let report = ControlCheck.check(inAlwaysHidden, visibility: .allShown)
        #expect(report.placement == .inOrder)
        #expect(!report.fillerInPlace)
        // Inside a hidden pair that sits the other way round.
        let inReversed: [ControlItem: ControlFrame] = [
            .alwaysHiddenDivider: frame(1916, 17), .alwaysHiddenExtension: frame(1933, 16),
            .hiddenExtension: frame(1949, 16), .hiddenFiller: frame(1965, 16), .hiddenDivider: frame(1981, 17),
            .icon: frame(1998, 40),
        ]
        #expect(ControlCheck.check(inReversed, visibility: .allShown).placement == .inOrder)
        // Another app's item beside the filler, 24 pt between the divider and the filler, still splits the pair.
        var split = inAlwaysHidden
        split[.alwaysHiddenDivider] = frame(1892, 17)
        #expect(ControlCheck.check(split, visibility: .allShown).placement == .outOfOrder)
        // And so does a filler that is turned off: its frame says nothing.
        var off = inAlwaysHidden
        off[.hiddenFiller] = frame(1933, 16, visible: false)
        #expect(ControlCheck.check(off, visibility: .allShown).placement == .outOfOrder)
    }

    @Test("R4.a: a filler at the left end of the bar is left out, and the five read as they do today", .tags(.negative))
    func fillerElsewhere() {
        var frames = shownFive
        frames[.hiddenFiller] = frame(1900, 16)
        #expect(ControlCheck.check(frames, visibility: .allShown) == ControlCheck.Report(placement: .inOrder))
        // Also where it shares an x with another item, or still sits at AppKit's placeholder.
        frames[.hiddenFiller] = frame(1932, 16)
        #expect(ControlCheck.check(frames, visibility: .allShown) == ControlCheck.Report(placement: .inOrder))
        frames[.hiddenFiller] = frame(0, 16)
        #expect(ControlCheck.check(frames, visibility: .allShown) == ControlCheck.Report(placement: .inOrder))
    }

    @Test("R4.b: a filler the user turned off, or one not made, is no missing item", .tags(.negative))
    func fillerOffOrAbsent() {
        var frames = shownFive
        frames[.hiddenFiller] = frame(1900, 16, visible: false)
        #expect(ControlCheck.check(frames, visibility: .allShown) == ControlCheck.Report(placement: .inOrder))
        #expect(ControlCheck.check(shownFive, visibility: .allShown) == ControlCheck.Report(placement: .inOrder))
        // An item NookBar cannot hide without still counts.
        frames[.hiddenExtension] = frame(1982, 16, visible: false)
        #expect(ControlCheck.check(frames, visibility: .allShown).placement == .missing(.hiddenExtension))
    }

    @Test("R4.c: a filler whose window reaches over the extension was dropped, and that lowers no pair")
    func fillerDropped() {
        var frames = collapsedSix
        frames[.hiddenFiller] = frame(1300, 133)
        let report = ControlCheck.check(frames, visibility: .collapsed)
        #expect(report.placement == .inOrder)
        #expect(report.fillerDropped)
        #expect(!report.fillerInPlace)
        #expect(report.dropped == nil)
        #expect(!ControlCheck.check(collapsedSix, visibility: .collapsed).fillerDropped)
    }

    // MARK: - R5: the repair

    private enum Entry {
        case own(ControlItem)
        case item(String)
    }

    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(text: "com.example." + name))
    }

    /// A reading of the bar with `entries` left to right, each item 24 pt wide.
    private func reading(_ entries: [Entry]) -> MenuBarReading {
        var x = 1800.0
        var scanned: [ScannedItem] = []
        var apps = [ScanTarget(processIdentifier: 1, bundleIdentifier: "com.lucasvu-labs.nookbar", name: "NookBar")]
        for (index, entry) in entries.enumerated() {
            switch entry {
            case .own(let control):
                scanned.append(
                    ScannedItem(
                        reading: ItemReading(
                            bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: control.identifier,
                            frame: ScreenRect(x: x, y: 3, width: 24, height: 24)),
                        appName: "NookBar"))
            case .item(let name):
                apps.append(
                    ScanTarget(
                        processIdentifier: Int32(index + 2), bundleIdentifier: "com.example." + name, name: name))
                scanned.append(
                    ScannedItem(
                        reading: ItemReading(
                            bundleIdentifier: "com.example." + name,
                            frame: ScreenRect(x: x, y: 3, width: 24, height: 24)),
                        appName: name))
            }
            x += 24
        }
        let scan = MenuBarScan(
            trusted: true, apps: apps.map { AppScan(target: $0, outcome: .read) }, items: scanned,
            duration: .milliseconds(20))
        return MenuBarReading(scan: scan, readAt: .now, readDate: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test("R5.a: a filler at the left end is dragged to just left of the extension, and then nothing is left to do")
    func repairMovesTheFiller() throws {
        let upgraded = reading([
            .own(.hiddenFiller), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("hidden"),
            .own(.hiddenDivider), .own(.hiddenExtension), .own(.icon), .item("clock"),
        ])
        #expect(ControlRepair.fillerMisplaced(in: upgraded))
        let move = try #require(ControlRepair.nextMove(in: upgraded))
        #expect(move.control == .hiddenFiller)
        #expect(move.anchor == .hiddenExtension)
        #expect(move.beforeAnchor)
        #expect(!ControlRepair.landed(move, in: upgraded))
        let repaired = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("hidden"), .own(.hiddenDivider),
            .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon), .item("clock"),
        ])
        #expect(ControlRepair.landed(move, in: repaired))
        #expect(ControlRepair.nextMove(in: repaired) == nil)
        #expect(!ControlRepair.fillerMisplaced(in: repaired))
    }

    @Test("R5.a: with the filler against the extension, a divider elsewhere is dragged to just left of the filler")
    func repairMovesTheDividerToTheFiller() throws {
        let split = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider), .item("stray"),
            .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon),
        ])
        let move = try #require(ControlRepair.nextMove(in: split))
        #expect(move.control == .hiddenDivider)
        #expect(move.anchor == .hiddenFiller)
        #expect(move.beforeAnchor)
        #expect(!ControlRepair.fillerMisplaced(in: split))
    }

    @Test("R5.b: a reading without the filler is repaired as today, and plans no move for it", .tags(.negative))
    func repairWithoutTheFiller() throws {
        let five = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("hidden"), .own(.hiddenDivider),
            .own(.hiddenExtension), .own(.icon),
        ])
        #expect(ControlRepair.nextMove(in: five) == nil)
        #expect(!ControlRepair.fillerMisplaced(in: five))
        let split = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider), .item("stray"),
            .own(.hiddenExtension), .own(.icon),
        ])
        let move = try #require(ControlRepair.nextMove(in: split))
        #expect(move.control == .hiddenDivider)
        #expect(move.anchor == .hiddenExtension)
    }

    // MARK: - R6: drags and the planner

    @Test("R6.c: an item dropped into its slot has landed with the filler between the hidden pair")
    func landedWithTheFiller() {
        let bar = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h1"), .own(.hiddenDivider),
            .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon), .item("v1"),
        ])
        #expect(ItemDrag.landed(ItemMove(item: key("h1"), after: .control(.alwaysHiddenDivider)), in: bar))
        #expect(ItemDrag.landed(ItemMove(item: key("v1"), after: .control(.icon)), in: bar))
    }

    @Test("R6.c: an item wedged between the divider and the filler still splits the pair", .tags(.negative))
    func notLandedWithASplitChain() {
        let bar = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h1"), .own(.hiddenDivider), .item("x"),
            .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon), .item("v1"),
        ])
        #expect(!ItemDrag.landed(ItemMove(item: key("h1"), after: .control(.alwaysHiddenDivider)), in: bar))
    }

    @Test("R6.c: a filler out of place is no slot: inside the other pair or before an item, a drop has still landed")
    func landedWithTheFillerOutOfPlace() {
        let inside = reading([
            .own(.alwaysHiddenDivider), .own(.hiddenFiller), .own(.alwaysHiddenExtension), .item("h1"),
            .own(.hiddenDivider), .own(.hiddenExtension), .own(.icon), .item("v1"),
        ])
        #expect(ItemDrag.landed(ItemMove(item: key("h1"), after: .control(.alwaysHiddenDivider)), in: inside))
        let between = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenFiller), .item("h1"),
            .own(.hiddenDivider), .own(.hiddenExtension), .own(.icon), .item("v1"),
        ])
        #expect(ItemDrag.landed(ItemMove(item: key("h1"), after: .control(.alwaysHiddenDivider)), in: between))
        let amongVisible = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h1"), .own(.hiddenDivider),
            .own(.hiddenExtension), .own(.icon), .item("v1"), .own(.hiddenFiller), .item("v2"),
        ])
        #expect(ItemDrag.landed(ItemMove(item: key("v2"), after: .item(key("v1"))), in: amongVisible))
        // A divider between an anchor and its item is still another slot.
        let wrong = reading([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider), .own(.hiddenExtension),
            .item("h1"), .own(.icon),
        ])
        #expect(!ItemDrag.landed(ItemMove(item: key("h1"), after: .control(.alwaysHiddenDivider)), in: wrong))
    }

    @Test("R6: the planner reads and plans a bar with the filler as it does the same bar without it")
    func plannerSkipsTheFiller() throws {
        let ah = ItemIdentity.own(ControlItem.alwaysHiddenDivider.identifier)
        let hd = ItemIdentity.own(ControlItem.hiddenDivider.identifier)
        let filler = ItemIdentity.own(ControlItem.hiddenFiller.identifier)
        let he = ItemIdentity.own(ControlItem.hiddenExtension.identifier)
        let icon = ItemIdentity.own(ControlItem.icon.identifier)
        func item(_ name: String) -> ItemIdentity { .stable(key(name)) }
        // With no icon in the reading, the first Visible item comes right after the Hidden pair.
        let withFiller = [ah, item("a"), hd, filler, he]
        let without = [ah, item("a"), hd, he]
        let target = Arrangement(visible: [key("a")])
        let planned = try ArrangementPlanner.moves(from: withFiller, to: target, zonesShown: true).get()
        #expect(planned == (try ArrangementPlanner.moves(from: without, to: target, zonesShown: true).get()))
        #expect(planned == [ItemMove(item: key("a"), after: .control(.hiddenDivider))])
        let full = [item("x"), ah, item("h1"), hd, filler, he, icon, item("v1")]
        let read = try ArrangementPlanner.read(full, zonesShown: true).get()
        #expect(read.visible == [key("v1")])
        #expect(read.hidden == [key("h1")])
        #expect(read.alwaysHidden == [key("x")])
    }

    // MARK: - R7: the press shields

    private static func item(x: Double, width: Double, drawn: Bool = true) -> ControlFrame {
        ControlFrame(frame: ScreenRect(x: x, y: 1410, width: width, height: 30), drawn: drawn, visible: true)
    }

    /// Hidden collapsed on the main display with a filler `length` points long against the extension.
    private static func shieldFacts(filler length: Double, divider: ControlFrame? = nil) -> PressShield.Facts {
        PressShield.Facts(
            frames: [
                .icon: item(x: 2097, width: 38),
                .hiddenExtension: item(x: 1381, width: 716),
                .hiddenFiller: item(x: 1381 - length - 16, width: length + 16),
                .hiddenDivider: divider ?? item(x: 1381 - length - 16 - 1216, width: 1216, drawn: false),
                .alwaysHiddenExtension: item(x: -2000, width: 716, drawn: false),
                .alwaysHiddenDivider: item(x: -3216, width: 1216, drawn: false),
            ],
            lengths: [
                .icon: 22, .hiddenExtension: 700, .hiddenFiller: length, .hiddenDivider: 1200,
                .alwaysHiddenExtension: 700, .alwaysHiddenDivider: 1200,
            ],
            settled: true, setAside: [])
    }

    @Test("R7.a: the filler has a shield of its own, and the 4 pt reach goes to the leftmost shield")
    func shieldOverTheFiller() {
        let rects = PressShield.rects(for: Self.shieldFacts(filler: 117), displays: [Self.lg, Self.builtIn])
        #expect(
            rects == [
                .hiddenFiller: ScreenRect(x: 1244, y: 1410, width: 137, height: 30),
                .hiddenExtension: ScreenRect(x: 1381, y: 1410, width: 716, height: 30),
            ])
    }

    @Test("R7.a: a filler at 0 pt in place is shielded too, since its 16 pt window still takes a press")
    func shieldOverAnIdleFiller() {
        let rects = PressShield.rects(for: Self.shieldFacts(filler: 0), displays: [Self.lg, Self.builtIn])
        #expect(
            rects == [
                .hiddenFiller: ScreenRect(x: 1361, y: 1410, width: 20, height: 30),
                .hiddenExtension: ScreenRect(x: 1381, y: 1410, width: 716, height: 30),
            ])
    }

    @Test("R7.b: with the divider drawn on the bar too, no shield reaches left of its window", .tags(.negative))
    func noReachBesideADrawnDivider() {
        let facts = Self.shieldFacts(filler: 117, divider: Self.item(x: 32, width: 1216))
        #expect(
            PressShield.rects(for: facts, displays: [Self.lg, Self.builtIn]) == [
                .hiddenDivider: ScreenRect(x: 32, y: 1410, width: 1216, height: 30),
                .hiddenFiller: ScreenRect(x: 1248, y: 1410, width: 133, height: 30),
                .hiddenExtension: ScreenRect(x: 1381, y: 1410, width: 716, height: 30),
            ])
    }

    @Test(
        "R7: a filler that is not against the extension gets no shield, and the extension keeps its reach",
        .tags(.negative))
    func noShieldForAFillerElsewhere() {
        var facts = Self.shieldFacts(filler: 0)
        facts.frames[.hiddenFiller] = Self.item(x: 300, width: 16)
        #expect(
            PressShield.rects(for: facts, displays: [Self.lg, Self.builtIn]) == [
                .hiddenExtension: ScreenRect(x: 1377, y: 1410, width: 720, height: 30)
            ])
    }

    // MARK: - R8: the pointer's stretch

    @Test("R8.a: the stretch of collapsed Hidden starts at the filler's window")
    func stretchWithTheFiller() {
        let frames: [ControlItem: ControlFrame] = [
            .icon: Self.item(x: 2097, width: 38),
            .hiddenExtension: Self.item(x: 1381, width: 716),
            .hiddenFiller: Self.item(x: 1248, width: 133),
            .hiddenDivider: Self.item(x: 32, width: 1216, drawn: false),
            .alwaysHiddenExtension: Self.item(x: -2000, width: 716, drawn: false),
            .alwaysHiddenDivider: Self.item(x: -3216, width: 1216, drawn: false),
        ]
        #expect(
            PointerReveal.stretches(frames: frames, visibility: .collapsed, display: Self.lg)
                == [.hidden: ScreenRect(x: 1248, y: 1410, width: 849, height: 30)])
    }
}
