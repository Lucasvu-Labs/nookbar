import Foundation
import NookBarCore
import Testing

/// What a saved reading, the user's edits and a new item's placement do to an arrangement (R1, R2, R3).
@Suite("Arrangement recording and edits")
struct ArrangementRecordingTests {
    private let ahd = ItemIdentity.own(ControlItem.alwaysHiddenDivider.identifier)
    private let ahe = ItemIdentity.own(ControlItem.alwaysHiddenExtension.identifier)
    private let hd = ItemIdentity.own(ControlItem.hiddenDivider.identifier)
    private let he = ItemIdentity.own(ControlItem.hiddenExtension.identifier)
    private let icon = ItemIdentity.own(ControlItem.icon.identifier)

    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(text: "com.example." + name))
    }

    private func item(_ name: String) -> ItemIdentity {
        .stable(key(name))
    }

    @Test("a recording keeps the reading's keys in its order, then the keys it lacks at the end of their zones")
    func recorded() {
        let saved = Arrangement(visible: [key("a"), key("gone"), key("b")], hidden: [key("m")])
        let observed = Arrangement(visible: [key("b"), key("a")], hidden: [key("x")], alwaysHidden: [key("m")])
        let result = saved.recorded(observed)
        #expect(result.visible == [key("b"), key("a"), key("gone")])
        #expect(result.hidden == [key("x")])
        #expect(result.alwaysHidden == [key("m")])
        #expect(result.allKeys.count == 5)
        #expect(result.contains(key("gone")))
        #expect(!result.contains(key("other")))
    }

    @Test("removing keys leaves the others in their zones and order")
    func removing() {
        let arrangement = Arrangement(visible: [key("a"), key("b")], hidden: [key("h")], alwaysHidden: [key("x")])
        #expect(
            arrangement.removing([key("b"), key("x")]) == Arrangement(visible: [key("a")], hidden: [key("h")]))
    }

    @Test("a move puts the item first in its zone, and Move Left and Right swap it inside Visible")
    func edits() {
        let arrangement = Arrangement(visible: [key("a"), key("b"), key("c")], hidden: [key("h")])
        #expect(
            arrangement.applying(.move(key("c"), to: .hidden))
                == Arrangement(visible: [key("a"), key("b")], hidden: [key("c"), key("h")]))
        #expect(
            arrangement.applying(.move(key("h"), to: .visible))
                == Arrangement(visible: [key("h"), key("a"), key("b"), key("c")]))
        #expect(arrangement.applying(.left(key("b"))).visible == [key("b"), key("a"), key("c")])
        #expect(arrangement.applying(.right(key("b"))).visible == [key("a"), key("c"), key("b")])
        #expect(
            arrangement.applying([.move(key("a"), to: .alwaysHidden), .right(key("b"))])
                == Arrangement(visible: [key("c"), key("b")], hidden: [key("h")], alwaysHidden: [key("a")]))
    }

    @Test("an edit naming an item the bar lacks, or moving past an end, changes nothing", .tags(.negative))
    func editsThatChangeNothing() {
        let arrangement = Arrangement(visible: [key("a"), key("b")], hidden: [key("h")])
        #expect(arrangement.applying(.move(key("gone"), to: .hidden)) == arrangement)
        #expect(arrangement.applying(.left(key("a"))) == arrangement)
        #expect(arrangement.applying(.right(key("b"))) == arrangement)
        #expect(arrangement.applying(.left(key("h"))) == arrangement)
    }

    @Test("a new item at the far left goes first in Hidden with one move, right of the always-hidden pair (R2.a)")
    func newItemIntoHidden() throws {
        let bar = [item("new"), ahd, ahe, hd, he, icon, item("a")]
        let observed = try ArrangementPlanner.read(bar, zonesShown: true).get()
        #expect(observed.alwaysHidden == [key("new")])
        let target = observed.removing([key("new")]).target(present: [key("new")], newItemZone: .hidden)
        #expect(target.hidden == [key("new")])
        #expect(target.alwaysHidden.isEmpty)
        let moves = try ArrangementPlanner.moves(from: bar, to: target, zonesShown: true).get()
        #expect(moves == [ItemMove(item: key("new"), after: .control(.alwaysHiddenDivider))])
    }

    @Test("with Visible for new items, the new item goes right of the icon (R2.b)")
    func newItemIntoVisible() throws {
        let bar = [item("new"), ahd, ahe, hd, he, icon, item("a")]
        let observed = try ArrangementPlanner.read(bar, zonesShown: true).get()
        let target = observed.removing([key("new")]).target(present: [key("new")], newItemZone: .visible)
        let moves = try ArrangementPlanner.moves(from: bar, to: target, zonesShown: true).get()
        #expect(moves == [ItemMove(item: key("new"), after: .control(.icon))])
    }

    @Test("a run's reasons and results read as case names and numbers")
    func reasonsAndResults() {
        #expect(ArrangeReason(.temporaryItems) == .temporaryItems)
        #expect(ArrangeReason(.zonesCollapsed) == .zonesProblem)
        #expect(ArrangeReason.blocked(.missionControl).name == "blocked mission-control")
        #expect(ArrangeResult.done(drags: 1).logDescription == "done after 1 drag")
        #expect(ArrangeResult.refused(.noAccessibility).logDescription == "refused: no-accessibility")
        #expect(ArrangeResult.failed(.notReached, drags: 3).logDescription == "failed: not-reached after 3 drags")
        #expect(ArrangeJob.apply([]).kind == .settings)
        #expect(ArrangeJob.keep.drags == false)
        #expect(ArrangeJob.place([key("a")]).drags)
    }
}
