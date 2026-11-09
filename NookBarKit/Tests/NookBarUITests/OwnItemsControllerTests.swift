import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The user's spacers, groups and widgets on fake status items (BAR-05, BAR-06, BAR-07, BAR-11, BAR-16, R5, R6, R10).
@MainActor
@Suite("Own items")
struct OwnItemsControllerTests {
    final class Rig {
        let store: FakeOwnItemsStore
        let mover = FakeMover()
        var made: [FakeOwnItem] = []
        var zonesShown = 0
        var events: [BarEvent] = []
        lazy var controller: OwnItemsController = {
            let controller = OwnItemsController(
                store: store,
                makeItem: { [unowned self] kind, id in
                    let item = FakeOwnItem(kind, id: id)
                    self.made.append(item)
                    return item
                }, mover: mover, showEveryZone: { [unowned self] in self.zonesShown += 1 })
            controller.onEvent = { [unowned self] in self.events.append($0) }
            return controller
        }()

        init(_ items: OwnItems = OwnItems()) {
            store = FakeOwnItemsStore(items)
        }

        func item(_ id: UUID) -> FakeOwnItem? {
            made.first { $0.id == id }
        }
    }

    private let spacerID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    private let groupID = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
    private let widgetID = UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!

    private func stored() -> OwnItems {
        OwnItems(
            spacers: [Spacer(id: spacerID, width: 24)],
            groups: [ItemGroup(id: groupID, name: "Work")],
            widgets: [Widget(id: widgetID, symbol: "bolt", badge: "Go", action: .secondaryBar)])
    }

    @Test("NookBar makes the items of layout.json: a 24 pt spacer, a group's button, a widget with its symbol and text")
    func start() {
        let rig = Rig(stored())
        rig.controller.start()
        #expect(rig.made.map(\.kind) == [.spacer, .group, .widget])
        #expect(rig.item(spacerID)?.length == 24)
        #expect(rig.item(groupID)?.symbol == "square.stack")
        #expect(rig.item(groupID)?.title == "")
        #expect(rig.item(widgetID)?.symbol == "bolt")
        #expect(rig.item(widgetID)?.title == "Go")
        #expect(rig.events == [.madeOwnItems(spacers: 1, groups: 1, widgets: 1)])
    }

    @Test("adding a spacer makes it 16 pt, saves it and shows every zone; 24 makes it 24 pt (R5.a)")
    func addSpacer() {
        let rig = Rig()
        rig.controller.start()
        let id = rig.controller.addSpacer()
        #expect(rig.item(id)?.length == 16)
        #expect(rig.store.items.spacers.map(\.width) == [16])
        #expect(rig.zonesShown == 1)
        rig.controller.setWidth(24, ofSpacer: id)
        #expect(rig.item(id)?.length == 24)
        #expect(rig.store.items.spacers.map(\.width) == [24])
    }

    @Test("deleting a spacer clears its autosave name before it leaves the menu bar (R5.e)", .tags(.negative))
    func removeSpacer() {
        let rig = Rig(stored())
        rig.controller.start()
        rig.controller.removeSpacer(spacerID)
        #expect(rig.item(spacerID)?.removed == true)
        #expect(rig.store.items.spacers.isEmpty)
    }

    @Test("quitting removes every item and keeps their autosave names (R5.c)", .tags(.negative))
    func removeAll() {
        let rig = Rig(stored())
        rig.controller.start()
        rig.controller.removeAll()
        #expect(rig.made.map(\.removed) == [false, false, false])
        #expect(rig.store.items == stored())
        #expect(rig.events.last == .removedOwnItems(3))
    }

    @Test("adding a Visible item to a group saves it with its zone and moves it to Hidden (R6.a)")
    func addMember() {
        let rig = Rig(stored())
        rig.controller.start()
        let refusal = rig.controller.addMember(
            BarFixture.key("a"), toGroup: groupID, reading: BarFixture.namedReading(), running: BarFixture.running)
        #expect(refusal == nil)
        #expect(
            rig.store.items.groups.first?.members == [GroupMember(key: BarFixture.key("a"), previousZone: .visible)])
        #expect(rig.mover.moves.map(\.key) == [BarFixture.key("a")])
        #expect(rig.mover.moves.map(\.zone) == [.hidden])
    }

    @Test("without Accessibility, or in a copy that records, nothing is saved or moved (R6.b)", .tags(.negative))
    func addMemberRefused() {
        let rig = Rig(stored())
        rig.mover.canDrag = false
        rig.mover.accessibilityAllowed = false
        rig.controller.start()
        #expect(
            rig.controller.addMember(
                BarFixture.key("a"), toGroup: groupID, reading: BarFixture.reading(), running: BarFixture.running)
                == .noAccessibility)
        #expect(rig.controller.refusal == .noAccessibility)
        rig.mover.accessibilityAllowed = true
        rig.mover.recordsDrags = true
        #expect(
            rig.controller.addMember(
                BarFixture.key("a"), toGroup: groupID, reading: BarFixture.reading(), running: BarFixture.running)
                == .recording)
        rig.mover.recordsDrags = false
        #expect(
            rig.controller.addMember(
                BarFixture.key("a"), toGroup: groupID, reading: BarFixture.reading(), running: BarFixture.running)
                == .cannotPost)
        #expect(rig.store.items.groups.first?.members.isEmpty == true)
        #expect(rig.mover.moves.isEmpty)
    }

    @Test(
        "while the profile in use is locked or a mode is on, a member is neither added nor removed (R5, R6 of slice 8)",
        .tags(.negative))
    func heldProfile() {
        var items = stored()
        items.groups[0].members = [GroupMember(key: BarFixture.key("b"), previousZone: .visible)]
        let rig = Rig(items)
        rig.controller.start()
        rig.mover.editBlock = .locked
        #expect(
            rig.controller.addMember(
                BarFixture.key("a"), toGroup: groupID, reading: BarFixture.namedReading(), running: BarFixture.running)
                == .locked)
        #expect(rig.controller.removeMember(BarFixture.key("b")) == .locked)
        rig.mover.editBlock = .modeOn
        #expect(rig.controller.removeGroup(groupID) == .modeOn)
        #expect(rig.store.items.groups.first?.members.map(\.key) == [BarFixture.key("b")])
        #expect(rig.mover.moves.isEmpty)
    }

    @Test(
        "with an item known only by position on the bar, a member is refused, not saved unmoved (review F8)",
        .tags(.negative))
    func cannotPlan() {
        let rig = Rig(stored())
        rig.controller.start()
        #expect(
            rig.controller.addMember(
                BarFixture.key("a"), toGroup: groupID, reading: BarFixture.reading(), running: BarFixture.running)
                == .cannotPlan)
        #expect(rig.store.items.groups.first?.members.isEmpty == true)
        #expect(rig.mover.moves.isEmpty)
    }

    @Test("removing a member moves it back to its zone (R6.c)")
    func removeMember() {
        var items = stored()
        items.groups[0].members = [GroupMember(key: BarFixture.key("a"), previousZone: .visible)]
        let rig = Rig(items)
        rig.controller.start()
        rig.controller.removeMember(BarFixture.key("a"))
        #expect(rig.store.items.groups.first?.members.isEmpty == true)
        #expect(rig.mover.moves.map(\.zone) == [.visible])
    }

    @Test("a group's button counts its members present: 3, then none, then 99+ (R6.d)")
    func titles() {
        var items = stored()
        items.groups[0].members = ["h1", "h2", "a", "gone"].map {
            GroupMember(key: BarFixture.key($0), previousZone: .visible)
        }
        let rig = Rig(items)
        rig.controller.start()
        rig.controller.refreshTitles(reading: BarFixture.reading(), running: BarFixture.running)
        #expect(rig.item(groupID)?.title == "3")
        rig.controller.refreshTitles(reading: BarFixture.reading(), running: [])
        #expect(rig.item(groupID)?.title == "")
        let many = (0..<120).map { index in BarFixture.item("com.example.m\(index)", x: Double(1000 + index * 30)) }
        var crowd = stored()
        crowd.groups[0].members = (0..<120).map {
            GroupMember(key: BarFixture.key("m\($0)"), previousZone: .hidden)
        }
        let crowded = Rig(crowd)
        crowded.controller.start()
        crowded.controller.refreshTitles(
            reading: BarFixture.reading(BarFixture.items() + many),
            running: Set((0..<120).map { "com.example.m\($0)" }))
        #expect(crowded.item(groupID)?.title == "99+")
    }

    @Test(
        "the add list leaves out items by position, system items, locked items and items in a group (R6.e)",
        .tags(.negative))
    func candidates() {
        var items = stored()
        items.groups[0].members = [GroupMember(key: BarFixture.key("h2"), previousZone: .visible)]
        let rig = Rig(items)
        rig.controller.start()
        let candidates = rig.controller.candidates(in: BarFixture.reading(), running: BarFixture.running)
        #expect(candidates.map(\.key) == [BarFixture.key("x"), BarFixture.key("h1"), BarFixture.key("a")])
        #expect(candidates.map(\.zone) == [.alwaysHidden, .hidden, .visible])
        #expect(
            rig.controller.addMember(
                BarFixture.key("h2"), toGroup: groupID, reading: BarFixture.reading(), running: BarFixture.running)
                == .inAnotherGroup)
    }

    @Test("deleting a group moves its members back and clears its button's autosave name")
    func removeGroup() {
        var items = stored()
        items.groups[0].members = [GroupMember(key: BarFixture.key("a"), previousZone: .visible)]
        let rig = Rig(items)
        rig.controller.start()
        rig.controller.removeGroup(groupID)
        #expect(rig.mover.moves.map(\.zone) == [.visible])
        #expect(rig.item(groupID)?.removed == true)
        #expect(rig.store.items.groups.isEmpty)
    }

    @Test("a widget's click runs its action and a group's button opens its group, each under its item (R10.a)")
    func clicks() {
        let rig = Rig(stored())
        var widgetActions: [WidgetAction] = []
        var groups: [UUID] = []
        rig.controller.onWidgetClick = { action, _ in widgetActions.append(action) }
        rig.controller.onGroupClick = { id, _ in groups.append(id) }
        rig.controller.start()
        rig.item(widgetID)?.onClick?()
        rig.item(groupID)?.onClick?()
        #expect(widgetActions == [.secondaryBar])
        #expect(groups == [groupID])
    }

    @Test(
        "a widget's text is cut to 12 characters, and deleting it clears its autosave name (R10.b, R10.c)",
        .tags(.negative))
    func widgets() {
        let rig = Rig()
        rig.controller.start()
        let id = rig.controller.addWidget(symbol: "bell", badge: "twenty characters!!!", action: .settings)
        #expect(rig.store.items.widgets.first?.badge == "twenty chara")
        #expect(rig.item(id)?.title == "twenty chara")
        rig.controller.removeWidget(id)
        #expect(rig.item(id)?.removed == true)
        #expect(rig.store.items.widgets.isEmpty)
    }
}
