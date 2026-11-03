import CoreGraphics
import Foundation
import NookBarCore
import Testing

func item(_ id: String, x: CGFloat, width: CGFloat = 30, fixed: Bool = false) -> MenuBarItem {
    MenuBarItem(
        id: id, bundleIdentifier: id, title: id, windowID: 0, ownerPID: 1,
        frame: CGRect(x: x, y: 0, width: width, height: 24), isFixed: fixed)
}

@Suite("ZoneState")
struct ZoneStateTests {
    @Test("showing the always-hidden zone shows the hidden zone; hiding the hidden zone hides both")
    func nesting() {
        var state = ZoneState.collapsed
        state.show(.alwaysHidden)
        #expect(state == .allShown)
        state.hide(.alwaysHidden)
        #expect(state.hiddenShown && !state.alwaysHiddenShown)
        state.show(.alwaysHidden)
        state.hide(.hidden)
        #expect(state == .collapsed)
        #expect(ZoneState(hiddenShown: false, alwaysHiddenShown: true) == .allShown)
    }

    @Test("a hidden zone's divider grows past the widest screen; a shown one is a line or a point")
    func lengths() {
        let collapsed = ZoneState.collapsed.dividerLengths(widestScreen: 3_000, showsDividerLine: true)
        #expect(collapsed.hidden == 3_500)
        #expect(collapsed.alwaysHidden == 3_500)
        var state = ZoneState.collapsed
        state.show(.hidden)
        let open = state.dividerLengths(widestScreen: 3_000, showsDividerLine: false)
        #expect(open.hidden == 1)
        #expect(open.alwaysHidden == 3_500)
        #expect(DividerLength.shown(showsLine: true) == 9)
    }

    @Test("auto-collapse waits while the pointer is in the menu bar or a menu is open")
    func autoCollapse() {
        let policy = AutoCollapsePolicy(delay: 5)
        #expect(policy.decide(pointerInMenuBar: false, menuOpen: false) == .collapse)
        #expect(policy.decide(pointerInMenuBar: true, menuOpen: false) == .wait(2))
        #expect(policy.decide(pointerInMenuBar: false, menuOpen: true) == .wait(2))
    }
}

@Suite("Menu bar space")
struct MenuBarSpaceTests {
    let screen = ScreenGeometry(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949),
        safeAreaTop: 33, auxiliaryLeft: CGRect(x: 0, y: 949, width: 660, height: 33),
        auxiliaryRight: CGRect(x: 852, y: 949, width: 660, height: 33), mainDisplayHeight: 982)

    @Test("the menu bar is as tall as the notch, and the notch spans between the two auxiliary areas")
    func notch() {
        #expect(screen.menuBarHeight == 33)
        #expect(screen.notchSpan == 660...852)
        #expect(screen.quartzMenuBar == CGRect(x: 0, y: 0, width: 1512, height: 33))
    }

    @Test("room ends at the app's menus or the notch, whichever is further right")
    func room() {
        let short = MenuBarSpace(screen: screen, appMenuRightEdge: 300)
        #expect(short.availableWidth == CGFloat(1512 - 852))
        let long = MenuBarSpace(screen: screen, appMenuRightEdge: 1000)
        #expect(long.availableWidth == CGFloat(1512 - 1024))
        #expect(long.fits(width: 400))
        #expect(!long.fits(width: 600))
        let items = [item("a", x: 1100, width: 300), item("b", x: 1400, width: 100), item("c", x: 900, width: 200)]
        #expect(long.overflowing(items, spacing: 0).map(\.id) == ["c"])
    }

    @Test("a wide display keeps everything shown only when it fits and the setting is on")
    func wideDisplay() {
        let wide = ScreenGeometry(
            frame: CGRect(x: 0, y: 0, width: 3008, height: 1692),
            visibleFrame: CGRect(x: 0, y: 0, width: 3008, height: 1668),
            mainDisplayHeight: 1692)
        let space = MenuBarSpace(screen: wide, appMenuRightEdge: 600)
        #expect(WideDisplayRule.keepsAllShown(space: space, allItemsWidth: 1000, enabled: true))
        #expect(!WideDisplayRule.keepsAllShown(space: space, allItemsWidth: 1000, enabled: false))
        #expect(!WideDisplayRule.keepsAllShown(space: space, allItemsWidth: 3000, enabled: true))
        #expect(
            !WideDisplayRule.keepsAllShown(
                space: MenuBarSpace(screen: screen, appMenuRightEdge: 200), allItemsWidth: 10, enabled: true))
    }
}

@Suite("Geometry")
struct GeometryTests {
    @Test("Cocoa and Quartz flip around the main display's height, and the flip undoes itself")
    func flip() {
        let cocoa = CGRect(x: 100, y: 958, width: 40, height: 24)
        let quartz = Geometry.quartzRect(fromCocoa: cocoa, mainDisplayHeight: 982)
        #expect(quartz == CGRect(x: 100, y: 0, width: 40, height: 24))
        #expect(Geometry.cocoaRect(fromQuartz: quartz, mainDisplayHeight: 982) == cocoa)
        #expect(Geometry.quartzPoint(fromCocoa: CGPoint(x: 5, y: 982), mainDisplayHeight: 982) == CGPoint(x: 5, y: 0))
    }

    @Test("overlap is intersection over union")
    func overlap() {
        let a = CGRect(x: 0, y: 0, width: 10, height: 10)
        #expect(Geometry.intersectionOverUnion(a, a) == 1)
        #expect(Geometry.intersectionOverUnion(a, a.offsetBy(dx: 5, dy: 0)) == CGFloat(50) / CGFloat(150))
        #expect(Geometry.intersectionOverUnion(a, a.offsetBy(dx: 20, dy: 0)) == 0)
    }
}

@Suite("ArrangementPlanner")
struct ArrangementPlannerTests {
    let controls: [ControlItem: CGRect] = [
        .alwaysHiddenDivider: CGRect(x: 100, y: 0, width: 9, height: 24),
        .hiddenDivider: CGRect(x: 300, y: 0, width: 9, height: 24),
        .master: CGRect(x: 320, y: 0, width: 26, height: 24),
    ]

    @Test("items are read into zones by the dividers left of them")
    func read() {
        let items = [item("a", x: 50), item("b", x: 150), item("c", x: 200), item("d", x: 400)]
        let arrangement = ArrangementPlanner.read(items: items, controls: controls)
        #expect(arrangement == Arrangement(visible: ["d"], hidden: ["b", "c"], alwaysHidden: ["a"]))
        #expect(
            arrangement.slots == [
                .item("a"), .control(.alwaysHiddenDivider), .item("b"), .item("c"), .control(.hiddenDivider),
                .control(.master), .item("d"),
            ])
        #expect(ArrangementPlanner.slots(items: items, controls: controls) == arrangement.slots)
    }

    @Test("a saved layout keeps its order, new items go to the chosen zone and fixed items stay at the right end")
    func target() {
        let present = [item("clock", x: 900, fixed: true), item("new", x: 10), item("b", x: 150), item("a", x: 400)]
        let saved = Arrangement(visible: ["a", "clock"], hidden: ["b", "gone"])
        let target = ArrangementPlanner.target(saved: saved, present: present, newItemZone: .hidden)
        #expect(target == Arrangement(visible: ["a", "clock"], hidden: ["b", "new"]))
        let visibleNew = ArrangementPlanner.target(saved: saved, present: present, newItemZone: .visible)
        #expect(visibleNew.visible == ["new", "a", "clock"])
    }

    @Test("only items off the longest common order move, each right of its new left neighbour")
    func moves() {
        let current: [ArrangementSlot] = [
            .item("a"), .control(.alwaysHiddenDivider), .item("b"), .control(.hiddenDivider), .control(.master),
            .item("c"), .item("d"),
        ]
        let target = Arrangement(visible: ["d", "c"], hidden: ["b", "a"]).slots
        let moves = ArrangementPlanner.moves(from: current, to: target)
        #expect(moves.count == 2)
        #expect(moves.allSatisfy { $0.itemID == "a" || $0.itemID == "d" || $0.itemID == "c" })
        #expect(ArrangementPlanner.moves(from: current, to: current).isEmpty)
    }

    @Test("Furl's own items never move, however the target puts them")
    func controlsStay() {
        let current: [ArrangementSlot] = [
            .control(.alwaysHiddenDivider), .control(.hiddenDivider), .control(.master), .item("a"),
        ]
        let target: [ArrangementSlot] = [
            .item("a"), .control(.alwaysHiddenDivider), .control(.hiddenDivider), .control(.master),
        ]
        #expect(ArrangementPlanner.moves(from: current, to: target) == [ItemMove(itemID: "a", anchor: nil)])
    }

    @Test("the drop point aims right of the anchor as it will be once the item is lifted")
    func dropPoint() {
        let moving = item("x", x: 400, width: 30)
        let frames: [ArrangementSlot: CGRect] = [
            .item("x"): moving.frame, .item("a"): CGRect(x: 200, y: 0, width: 40, height: 24),
            .item("b"): CGRect(x: 500, y: 0, width: 40, height: 24),
        ]
        // "a" is left of "x", so lifting "x" shifts it right by 30.
        #expect(
            ArrangementPlanner.dropPoint(moving: moving, anchor: .item("a"), frames: frames) == CGPoint(x: 268, y: 12))
        #expect(
            ArrangementPlanner.dropPoint(moving: moving, anchor: .item("b"), frames: frames) == CGPoint(x: 538, y: 12))
        #expect(ArrangementPlanner.dropPoint(moving: moving, anchor: nil, frames: frames) == CGPoint(x: 232, y: 12))
        #expect(ArrangementPlanner.dropPoint(moving: moving, anchor: .item("gone"), frames: frames) == nil)
    }

    @Test("an arrangement keeps absent items when merged into a saved one, and can drop them")
    func mergeAndKeep() {
        let read = Arrangement(visible: ["a"], hidden: ["b"])
        let saved = Arrangement(visible: ["a", "gone"], hidden: ["b"], alwaysHidden: ["away"])
        #expect(
            read.merged(keepingAbsentFrom: saved)
                == Arrangement(visible: ["a", "gone"], hidden: ["b"], alwaysHidden: ["away"]))
        #expect(saved.keeping(["a", "b"]) == read)
        var moved = read
        moved.move("a", to: .hidden, at: 0)
        #expect(moved == Arrangement(visible: [], hidden: ["a", "b"]))
        #expect(moved.zone(of: "a") == .hidden)
    }
}
