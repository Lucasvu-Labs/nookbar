import Foundation
import NookBarCore
import Testing

@Suite("Arrangement planner")
struct ArrangementPlannerTests {
    private let ah = ItemIdentity.own(ControlItem.alwaysHiddenDivider.identifier)
    private let hd = ItemIdentity.own(ControlItem.hiddenDivider.identifier)
    private let icon = ItemIdentity.own(ControlItem.icon.identifier)

    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(text: "com.example." + name))
    }

    private func item(_ name: String) -> ItemIdentity {
        .stable(key(name))
    }

    private func moves(_ current: [ItemIdentity], _ target: Arrangement) -> [ItemMove]? {
        try? ArrangementPlanner.moves(from: current, to: target, zonesShown: true).get()
    }

    /// The bar after `moves`, made as ⌘-drags would make them.
    private func applying(_ moves: [ItemMove], to current: [ItemIdentity]) -> [ItemIdentity] {
        var bar = current
        for move in moves {
            guard let from = bar.firstIndex(of: .stable(move.item)) else { continue }
            let moved = bar.remove(at: from)
            let anchor: Int? =
                switch move.after {
                case .item(let key): bar.firstIndex(of: .stable(key))
                case .control(let control): bar.firstIndex(of: .own(control.identifier))
                case nil: nil
                }
            bar.insert(moved, at: anchor.map { $0 + 1 } ?? 0)
        }
        return bar
    }

    @Test("a b c d to a c b d is one move")
    func oneSwap() throws {
        let current = [ah, hd, icon, item("a"), item("b"), item("c"), item("d")]
        let target = Arrangement(visible: ["a", "c", "b", "d"].map(key))
        let planned = try #require(moves(current, target))
        #expect(planned.count == 1)
        let result = try ArrangementPlanner.read(applying(planned, to: current), zonesShown: true).get()
        #expect(result.visible == target.visible)
    }

    @Test("a visible item dropped into an empty Hidden goes right of the always-hidden divider")
    func intoEmptyHidden() {
        let current = [ah, hd, icon, item("a")]
        let target = Arrangement(hidden: [key("a")])
        #expect(moves(current, target) == [ItemMove(item: key("a"), after: .control(.alwaysHiddenDivider))])
    }

    @Test("a bar that matches its target, Hidden's order aside, needs no move")
    func matchingBar() {
        let exact = [item("x"), ah, item("h1"), item("h2"), hd, icon, item("v1")]
        let target = Arrangement(visible: [key("v1")], hidden: [key("h1"), key("h2")], alwaysHidden: [key("x")])
        #expect(moves(exact, target) == [])
    }

    @Test("reorders inside Hidden and Always hidden produce moves to match target order (SPEC-5 R3)")
    func reordersInAllZones() throws {
        let current = [item("x2"), item("x1"), ah, item("h2"), item("h1"), hd, icon, item("v1")]
        let target = Arrangement(
            visible: [key("v1")], hidden: [key("h1"), key("h2")], alwaysHidden: [key("x1"), key("x2")])
        let planned = try #require(moves(current, target))
        #expect(!planned.isEmpty)
        #expect(try ArrangementPlanner.read(applying(planned, to: current), zonesShown: true).get() == target)
    }

    @Test("an item the saved arrangement lacks goes first in the new-item zone")
    func newItem() {
        let saved = Arrangement(visible: [key("v1")])
        let target = saved.target(present: [key("n"), key("v1")], newItemZone: .hidden)
        #expect(target.hidden == [key("n")])
        let current = [item("n"), ah, hd, icon, item("v1")]
        #expect(moves(current, target) == [ItemMove(item: key("n"), after: .control(.alwaysHiddenDivider))])
        #expect(saved.target(present: [key("n")], newItemZone: .visible).visible == [key("n"), key("v1")])
    }

    @Test("an item known only by position stops the plan", .tags(.negative))
    func temporaryItemRefused() {
        let current = [ah, hd, icon, item("a"), .temporary(TemporaryItemKey(bundleIdentifier: "com.x", position: 4))]
        #expect(
            ArrangementPlanner.moves(from: current, to: Arrangement(), zonesShown: true) == .failure(.temporaryItems))
    }

    @Test("dividers out of order or missing stop the plan", .tags(.negative))
    func controlsRefused() {
        #expect(
            ArrangementPlanner.moves(from: [hd, ah, icon], to: Arrangement(), zonesShown: true)
                == .failure(.controlsOutOfOrder))
        #expect(
            ArrangementPlanner.moves(from: [ah, icon, hd], to: Arrangement(), zonesShown: true)
                == .failure(.controlsOutOfOrder))
        #expect(
            ArrangementPlanner.moves(from: [ah, icon], to: Arrangement(), zonesShown: true)
                == .failure(.controlsMissing))
        #expect(ArrangementPlanner.read([icon, item("a")], zonesShown: true) == .failure(.controlsMissing))
    }

    @Test("an app moving between one and several items keeps its zone", .tags(.negative))
    func keyFormChangeKeepsTheZone() throws {
        let app = try #require(ItemKey(text: "com.example.app"))
        let first = try #require(ItemKey(text: "com.example.app/A"))
        let second = try #require(ItemKey(text: "com.example.app/B"))
        let grown = Arrangement(visible: [app]).target(present: [first, second], newItemZone: .hidden)
        #expect(grown.zone(of: first) == .visible)
        #expect(grown.zone(of: second) == .visible)
        #expect(grown.visible == [app, first, second])
        let shrunk = Arrangement(visible: [first], hidden: [second]).target(present: [app], newItemZone: .hidden)
        #expect(shrunk.zone(of: app) == .visible)
        let other = try #require(ItemKey(text: "com.example.app/C"))
        #expect(Arrangement(visible: [first]).target(present: [other], newItemZone: .hidden).zone(of: other) == .hidden)
    }

    @Test("two unnamed items of one app make reading the bar fail", .tags(.negative))
    func readingRefusesTemporaryItems() {
        let readings = [
            ItemReading(
                bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: ControlItem.alwaysHiddenDivider.identifier),
            ItemReading(bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: ControlItem.hiddenDivider.identifier),
            ItemReading(bundleIdentifier: "com.example.stats"),
            ItemReading(bundleIdentifier: "com.example.stats"),
        ]
        #expect(
            ArrangementPlanner.read(ItemIdentity.identities(of: readings), zonesShown: true)
                == .failure(.temporaryItems))
    }

    @Test("a reading taken while a zone was collapsed stops the plan", .tags(.negative))
    func collapsedReadingRefused() {
        let current = [ah, item("a"), hd, icon, item("b")]
        #expect(ArrangementPlanner.read(current, zonesShown: false) == .failure(.zonesCollapsed))
        #expect(
            (try? ArrangementPlanner.moves(from: current, to: Arrangement(visible: [key("a")]), zonesShown: false)
                .get()) == nil)
        if case .failure(let refusal) = ArrangementPlanner.moves(from: current, to: Arrangement(), zonesShown: false) {
            #expect(refusal == .zonesCollapsed)
        } else {
            Issue.record("the planner planned from a collapsed reading")
        }
    }

    @Test(
        "the extensions, always on, are NookBar's: a reading with every zone shown plans as usual and never moves them")
    func extensionsStay() throws {
        let alwaysHiddenExtension = ItemIdentity.own(ControlItem.alwaysHiddenExtension.identifier)
        let hiddenExtension = ItemIdentity.own(ControlItem.hiddenExtension.identifier)
        let current = [ah, alwaysHiddenExtension, item("a"), hd, hiddenExtension, icon, item("b")]
        #expect(
            ArrangementPlanner.read(current, zonesShown: true)
                == .success(Arrangement(visible: [key("b")], hidden: [key("a")])))
        let moves = try ArrangementPlanner.moves(
            from: current, to: Arrangement(visible: [key("a"), key("b")]), zonesShown: true
        ).get()
        #expect(moves == [ItemMove(item: key("a"), after: .control(.icon))])
    }

    @Test("system items and NookBar's other items stay out of the plan")
    func systemItemsNeverMove() throws {
        let spacer = ItemIdentity.own(ItemIdentity.ownIdentifierPrefix + "spacer.1")
        let current = [ah, hd, icon, .system(position: 3), item("v1"), spacer, .system(position: 6)]
        #expect(moves(current, Arrangement(visible: [key("v1")])) == [])
        #expect(try ArrangementPlanner.read(current, zonesShown: true).get() == Arrangement(visible: [key("v1")]))
    }

    @Test("zones change and Visible reorders with one move per item off the common subsequence")
    func mixedChanges() throws {
        let current = [item("a"), ah, item("b"), hd, icon, item("c"), item("d")]
        let target = Arrangement(visible: [key("d"), key("b")], hidden: [key("a")], alwaysHidden: [key("c")])
        let planned = try #require(moves(current, target))
        #expect(planned.count == 3)
        #expect(try ArrangementPlanner.read(applying(planned, to: current), zonesShown: true).get() == target)
    }

    @Test("a key listed in two zones keeps its first place, and an arrangement is saved as key text")
    func arrangementValues() throws {
        let arrangement = Arrangement(visible: [key("a")], hidden: [key("a"), key("b")])
        #expect(arrangement.hidden == [key("b")])
        #expect(arrangement.zone(of: key("a")) == .visible)
        let data = try JSONEncoder().encode(arrangement)
        #expect(try JSONDecoder().decode(Arrangement.self, from: data) == arrangement)
        #expect(String(decoding: data, as: UTF8.self).contains("com.example.b"))
    }

    @Test("valid UUID own items (spacer, group, widget) are read and moved across zones per Profile (SPEC-001 R1.b)")
    func ownItemsPlannedPerProfile() throws {
        let groupID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let spacerID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let groupIdentity = ItemIdentity.own(OwnItemKind.group.identifier(groupID))
        let spacerIdentity = ItemIdentity.own(OwnItemKind.spacer.identifier(spacerID))
        let groupKey = ItemKey.ownItem(.group, id: groupID)
        let spacerKey = ItemKey.ownItem(.spacer, id: spacerID)

        let current = [ah, hd, icon, groupIdentity, item("a"), spacerIdentity, item("b")]
        let readResult = try ArrangementPlanner.read(current, zonesShown: true).get()
        #expect(readResult == Arrangement(visible: [groupKey, key("a"), spacerKey, key("b")]))

        let target = Arrangement(visible: [key("a"), spacerKey, key("b")], hidden: [groupKey])
        let planned = try #require(moves(current, target))
        #expect(planned == [ItemMove(item: groupKey, after: .control(.alwaysHiddenDivider))])
    }
}
