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

    private let spacerID = unwrapped(UUID(uuidString: "00000000-0000-0000-0000-00000000000A"))
    private let groupID = unwrapped(UUID(uuidString: "00000000-0000-0000-0000-00000000000B"))
    private let widgetID = unwrapped(UUID(uuidString: "00000000-0000-0000-0000-00000000000C"))

    private func stored() -> OwnItems {
        OwnItems(
            spacers: [Spacer(id: spacerID, width: 24)],
            groups: [ItemGroup(id: groupID, name: "Work")],
            widgets: [Widget(id: widgetID, symbol: "bolt", badge: "Go", action: .secondaryBar)])
    }

    @Test("NookBar makes the items of layout.json: a 24 pt spacer, a group's button, a widget with its symbol and text")
    func start() async {
        let rig = Rig(stored())
        await rig.controller.start()
        #expect(rig.made.map(\.kind) == [.spacer, .group, .widget])
        #expect(rig.item(spacerID)?.length == 24)
        #expect(rig.item(groupID)?.symbol == "square.stack")
        #expect(rig.item(groupID)?.title == "")
        #expect(rig.item(widgetID)?.symbol == "bolt")
        #expect(rig.item(widgetID)?.title == "Go")
        #expect(rig.events == [.madeOwnItems(spacers: 1, groups: 1, widgets: 1)])
    }

    @Test("adding a spacer makes it 16 pt, saves it and shows every zone; 24 makes it 24 pt (R5.a)")
    func addSpacer() async {
        let rig = Rig()
        await rig.controller.start()
        let id = rig.controller.addSpacer()
        #expect(rig.item(id)?.length == 16)
        #expect(rig.store.items.spacers.map(\.width) == [16])
        #expect(rig.zonesShown == 1)
        rig.controller.setWidth(24, ofSpacer: id)
        #expect(rig.item(id)?.length == 24)
        #expect(rig.store.items.spacers.map(\.width) == [24])
    }

    @Test("deleting a spacer clears its autosave name before it leaves the menu bar (R5.e)", .tags(.negative))
    func removeSpacer() async {
        let rig = Rig(stored())
        await rig.controller.start()
        rig.controller.removeSpacer(spacerID)
        #expect(rig.item(spacerID)?.removed == true)
        #expect(rig.store.items.spacers.isEmpty)
    }

    @Test("quitting removes every item and keeps their autosave names (R5.c)", .tags(.negative))
    func removeAll() async {
        let rig = Rig(stored())
        await rig.controller.start()
        rig.controller.removeAll()
        #expect(rig.made.map(\.removed) == [false, false, false])
        #expect(rig.store.items == stored())
        #expect(rig.events.last == .removedOwnItems(3))
    }

    @Test("a quit that comes before start keeps start from making items (review F5, SPEC-005 R4.b)", .tags(.negative))
    func removeAllBeforeStart() async {
        let rig = Rig(stored())
        rig.controller.removeAll()
        await rig.controller.start()
        #expect(rig.made.isEmpty)
    }

    @Test("adding a Visible item to a group saves it with its zone and moves it to Hidden (R6.a)")
    func addMember() async {
        let rig = Rig(stored())
        await rig.controller.start()
        let refusal = rig.controller.addMember(
            BarFixture.key("a"), toGroup: groupID, reading: BarFixture.namedReading(), running: BarFixture.running)
        #expect(refusal == nil)
        #expect(
            rig.store.items.groups.first?.members == [GroupMember(key: BarFixture.key("a"), previousZone: .visible)])
        #expect(rig.mover.moves.map(\.key) == [BarFixture.key("a")])
        #expect(rig.mover.moves.map(\.zone) == [.hidden])
    }

    @Test("without Accessibility, or in a copy that records, nothing is saved or moved (R6.b)", .tags(.negative))
    func addMemberRefused() async {
        let rig = Rig(stored())
        rig.mover.canDrag = false
        rig.mover.accessibilityAllowed = false
        await rig.controller.start()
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
    func heldProfile() async {
        var items = stored()
        items.groups[0].members = [GroupMember(key: BarFixture.key("b"), previousZone: .visible)]
        let rig = Rig(items)
        await rig.controller.start()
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
    func cannotPlan() async {
        let rig = Rig(stored())
        await rig.controller.start()
        #expect(
            rig.controller.addMember(
                BarFixture.key("a"), toGroup: groupID, reading: BarFixture.reading(), running: BarFixture.running)
                == .cannotPlan)
        #expect(rig.store.items.groups.first?.members.isEmpty == true)
        #expect(rig.mover.moves.isEmpty)
    }

    @Test("removing a member moves it back to its zone (R6.c)")
    func removeMember() async {
        var items = stored()
        items.groups[0].members = [GroupMember(key: BarFixture.key("a"), previousZone: .visible)]
        let rig = Rig(items)
        await rig.controller.start()
        rig.controller.removeMember(BarFixture.key("a"))
        #expect(rig.store.items.groups.first?.members.isEmpty == true)
        #expect(rig.mover.moves.map(\.zone) == [.visible])
    }

    @Test("a group's button counts its members present: 3, then none, then 99+ (R6.d)")
    func titles() async {
        var items = stored()
        items.groups[0].members = ["h1", "h2", "a", "gone"].map {
            GroupMember(key: BarFixture.key($0), previousZone: .visible)
        }
        let rig = Rig(items)
        await rig.controller.start()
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
        await crowded.controller.start()
        crowded.controller.refreshTitles(
            reading: BarFixture.reading(BarFixture.items() + many),
            running: Set((0..<120).map { "com.example.m\($0)" }))
        #expect(crowded.item(groupID)?.title == "99+")
    }

    @Test(
        "the add list leaves out items by position, system items, locked items and items in a group (R6.e)",
        .tags(.negative))
    func candidates() async {
        var items = stored()
        items.groups[0].members = [GroupMember(key: BarFixture.key("h2"), previousZone: .visible)]
        let rig = Rig(items)
        await rig.controller.start()
        let candidates = rig.controller.candidates(in: BarFixture.reading(), running: BarFixture.running)
        #expect(candidates.map(\.key) == [BarFixture.key("x"), BarFixture.key("h1"), BarFixture.key("a")])
        #expect(candidates.map(\.zone) == [.alwaysHidden, .hidden, .visible])
        #expect(
            rig.controller.addMember(
                BarFixture.key("h2"), toGroup: groupID, reading: BarFixture.reading(), running: BarFixture.running)
                == .inAnotherGroup)
    }

    @Test("deleting a group moves its members back and clears its button's autosave name")
    func removeGroup() async {
        var items = stored()
        items.groups[0].members = [GroupMember(key: BarFixture.key("a"), previousZone: .visible)]
        let rig = Rig(items)
        await rig.controller.start()
        rig.controller.removeGroup(groupID)
        #expect(rig.mover.moves.map(\.zone) == [.visible])
        #expect(rig.item(groupID)?.removed == true)
        #expect(rig.store.items.groups.isEmpty)
    }

    @Test("a widget's click runs its action and a group's button opens its group, each under its item (R10.a)")
    func clicks() async {
        let rig = Rig(stored())
        var widgetActions: [WidgetAction] = []
        var groups: [UUID] = []
        rig.controller.onWidgetClick = { action, _ in widgetActions.append(action) }
        rig.controller.onGroupClick = { id, _ in groups.append(id) }
        await rig.controller.start()
        rig.item(widgetID)?.onClick?()
        rig.item(groupID)?.onClick?()
        #expect(widgetActions == [.secondaryBar])
        #expect(groups == [groupID])
    }

    @Test(
        "a widget's text is cut to 12 characters, and deleting it clears its autosave name (R10.b, R10.c)",
        .tags(.negative))
    func widgets() async {
        let rig = Rig()
        await rig.controller.start()
        let id = rig.controller.addWidget(symbol: "bell", badge: "twenty characters!!!", action: .settings)
        #expect(rig.store.items.widgets.first?.badge == "twenty chara")
        #expect(rig.item(id)?.title == "twenty chara")
        rig.controller.removeWidget(id)
        #expect(rig.item(id)?.removed == true)
        #expect(rig.store.items.widgets.isEmpty)
    }

    @Test(
        "start places own items sequentially waiting for each x != 0 anchor and removeAll aborts creation (SPEC-5 R4.a, R4.b)"
    )
    func sequentialStartAndCancel() async {
        let s1 = UUID()
        let s2 = UUID()
        let items = OwnItems(
            spacers: [Spacer(id: s1, width: 16), Spacer(id: s2, width: 24)], groups: [], widgets: [Widget(id: widgetID)]
        )
        final class Counter {
            var sleeps = 0
            var created = 0
            var items: [FakeOwnItem] = []
            weak var controller: OwnItemsController?
        }
        let timeoutState = Counter()
        let timeoutController = OwnItemsController(
            store: FakeOwnItemsStore(items),
            makeItem: { kind, id in
                let fake = FakeOwnItem(kind, id: id)
                fake.anchor = nil
                timeoutState.items.append(fake)
                return fake
            }, mover: FakeMover(), showEveryZone: {},
            sleep: { _ in
                await MainActor.run { timeoutState.sleeps += 1 }
            })
        // Without anchor becoming placed, each of the 3 items polls up to 1s timeout (50 x 20 ms = 150 sleeps) cleanly.
        await timeoutController.start()
        #expect(timeoutState.sleeps == 150)
        #expect(timeoutState.items.count == 3)

        let seqState = Counter()
        let placedSeq = OwnItemsController(
            store: FakeOwnItemsStore(items),
            makeItem: { kind, id in
                let fake = FakeOwnItem(kind, id: id)
                fake.anchor = nil
                seqState.items.append(fake)
                return fake
            }, mover: FakeMover(), showEveryZone: {},
            sleep: { _ in
                await MainActor.run {
                    seqState.sleeps += 1
                    if seqState.sleeps == 2, let first = seqState.items.first {
                        seqState.created = seqState.items.count
                        first.anchor = BarFixture.anchor
                    } else if seqState.sleeps >= 4 {
                        for item in seqState.items { item.anchor = BarFixture.anchor }
                    }
                }
            })
        await placedSeq.start()
        #expect(seqState.created == 1)
        #expect(seqState.items.count == 3)

        // Cancel mid-start via removeAll: second item must never be made.
        let cancelState = Counter()
        let controller = OwnItemsController(
            store: FakeOwnItemsStore(items),
            makeItem: { kind, id in
                let fake = FakeOwnItem(kind, id: id)
                fake.anchor = nil
                cancelState.items.append(fake)
                return fake
            }, mover: FakeMover(), showEveryZone: {},
            sleep: { _ in
                await MainActor.run { cancelState.controller?.removeAll() }
            })
        cancelState.controller = controller
        var removedCount = 0
        controller.onEvent = { event in
            if case .removedOwnItems = event { removedCount += 1 }
        }
        await controller.start()
        #expect(cancelState.items.count == 1)
        #expect(removedCount == 1)
    }

    @Test(
        "R6.a/R6.b: removeMember and non-empty removeGroup check drag conditions, while empty removeGroup deletes freely",
        .tags(.negative))
    func removeMemberAndGroupDragGuards() async {
        for (label, configure, expected): (String, (FakeMover) -> Void, OwnItemsController.Refusal) in [
            ("noAccessibility", { $0.accessibilityAllowed = false }, .noAccessibility),
            ("recording", { $0.recordsDrags = true }, .recording),
            ("cannotPost", { $0.canDrag = false }, .cannotPost),
        ] {
            var items = stored()
            items.groups[0].members = [GroupMember(key: BarFixture.key("a"), previousZone: .visible)]
            let rig = Rig(items)
            await rig.controller.start()
            configure(rig.mover)

            #expect(rig.controller.removeMember(BarFixture.key("a")) == expected, Comment(rawValue: label))
            #expect(rig.store.items.groups.first?.members.count == 1, Comment(rawValue: label))
            #expect(rig.mover.moves.isEmpty, Comment(rawValue: label))
            #expect(rig.controller.refusal == expected, Comment(rawValue: label))

            #expect(rig.controller.removeGroup(groupID) == expected, Comment(rawValue: label))
            #expect(rig.store.items.groups.count == 1, Comment(rawValue: label))
            #expect(rig.mover.moves.isEmpty, Comment(rawValue: label))
            #expect(rig.item(groupID)?.removed == nil, Comment(rawValue: label))
        }

        // Empty group deletes freely even when Accessibility is missing.
        let emptyRig = Rig(stored())
        await emptyRig.controller.start()
        emptyRig.mover.accessibilityAllowed = false
        #expect(emptyRig.controller.removeGroup(groupID) == nil)
        #expect(emptyRig.store.items.groups.isEmpty)
        #expect(emptyRig.item(groupID)?.removed == true)
    }

    @Test("R2.a: spacer width clamps to 8...80 pt rounded and forwards SpacerStyle to OwnStatusItemHosting")
    func spacerWidthClampingAndStyle() async {
        let rig = Rig(stored())
        await rig.controller.start()
        rig.controller.setWidth(44.6, ofSpacer: spacerID)
        #expect(rig.item(spacerID)?.length == 45)
        #expect(rig.store.items.spacers.first?.width == 45)

        rig.controller.setWidth(200, ofSpacer: spacerID)
        #expect(rig.item(spacerID)?.length == 80)
        rig.controller.setWidth(2, ofSpacer: spacerID)
        #expect(rig.item(spacerID)?.length == 8)
        rig.controller.setWidth(.nan, ofSpacer: spacerID)
        #expect(rig.item(spacerID)?.length == 16)

        rig.controller.setStyle(.line, ofSpacer: spacerID)
        #expect(rig.item(spacerID)?.spacerStyle == .line)
        #expect(rig.store.items.spacers.first?.style == .line)

        let dotID = rig.controller.addSpacer(width: 48, style: .dot)
        #expect(rig.item(dotID)?.length == 48)
        #expect(rig.item(dotID)?.spacerStyle == .dot)
        #expect(rig.store.items.spacers.last?.style == .dot)
    }

    @Test("R2.b: ItemGroup updates symbol, combined name+badge title, member order and opensOnHover after hoverDelay")
    func groupCustomTitleSymbolOrderAndHover() async {
        let time = FakeTime()
        var items = stored()
        items.groups[0].members = [
            GroupMember(key: BarFixture.key("h2"), previousZone: .visible),
            GroupMember(key: BarFixture.key("a"), previousZone: .visible),
        ]
        let store = FakeOwnItemsStore(items)
        var made: [FakeOwnItem] = []
        let controller = OwnItemsController(
            store: store,
            makeItem: { kind, id in
                let fake = FakeOwnItem(kind, id: id)
                made.append(fake)
                return fake
            },
            mover: FakeMover(), showEveryZone: {}, hoverDelay: { 250 }, sleep: { try await time.sleep($0) })
        var hovered: [(UUID, BarAnchor?)] = []
        controller.onGroupHover = { id, anchor in hovered.append((id, anchor)) }

        await controller.start()
        var updated = store.items.groups[0]
        updated.symbol = "folder"
        updated.showsName = true
        updated.showsBadge = true
        updated.opensOnHover = true
        controller.updateGroup(updated)
        controller.moveMember(inGroup: groupID, from: 1, to: 0)
        controller.refreshTitles(reading: BarFixture.reading(), running: BarFixture.running)

        let host = made.first { $0.id == groupID }
        #expect(host?.symbol == "folder")
        #expect(host?.title == "Work 2")
        #expect(store.items.groups[0].customOrder)
        #expect(store.items.groups[0].members.map(\.key) == [BarFixture.key("a"), BarFixture.key("h2")])

        // Leaving before delay cancels hover open.
        host?.onHoverChanged?(true)
        host?.onHoverChanged?(false)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(hovered.isEmpty)

        // Resting across hoverDelay opens the group with its anchor.
        host?.onHoverChanged?(true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(hovered.map(\.0) == [groupID])
        #expect(hovered.first?.1 == BarFixture.anchor)
        #expect(time.sleeps.contains(.milliseconds(250)))
    }

    @Test(
        "R2.c/INV1: disabling a Widget removes its status item while keeping its record, re-enabling makes one, and runWidget fires action without moves",
        .tags(.negative))
    func widgetEnableDisableTemplateAndRun() async {
        var initial = stored()
        let disabledID = UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!
        initial.widgets.append(
            Widget(id: disabledID, symbol: "eye", badge: "", action: .toggleHidden, isEnabled: false))
        let rig = Rig(initial)
        var actions: [WidgetAction] = []
        rig.controller.onWidgetClick = { action, _ in actions.append(action) }

        await rig.controller.start()
        // Disabled widget at launch makes no status item host.
        #expect(rig.item(disabledID) == nil)
        #expect(rig.item(widgetID) != nil)

        // Disable active widget: host removed keeping position, record stays in store.
        let initialHost = rig.item(widgetID)
        rig.controller.setWidgetEnabled(false, id: widgetID)
        #expect(initialHost?.removed == false)
        #expect(rig.store.items.widgets.first { $0.id == widgetID }?.isEnabled == false)

        // Re-enable active widget twice: creates only 1 new host.
        let countBefore = rig.made.filter { $0.id == widgetID }.count
        rig.controller.setWidgetEnabled(true, id: widgetID)
        rig.controller.setWidgetEnabled(true, id: widgetID)
        #expect(rig.made.filter { $0.id == widgetID }.count == countBefore + 1)
        #expect(rig.store.items.widgets.first { $0.id == widgetID }?.isEnabled == true)

        // Template widget + runWidget triggers action with zero synthetic moves.
        let searchID = rig.controller.addWidget(from: .quickSearch)
        #expect(rig.store.items.widgets.first { $0.id == searchID }?.symbol == "magnifyingglass")
        #expect(rig.store.items.widgets.first { $0.id == searchID }?.action == .quickSearch)
        rig.controller.runWidget(searchID)
        #expect(actions == [.quickSearch])
        #expect(rig.mover.moves.isEmpty)
    }

    @Test("R1/R1.c: ownItemSpans reports placed active items and deleting an own item fires onOwnItemRemoved")
    func ownItemSpansAndRemovalPrunesCallback() async {
        let rig = Rig(stored())
        var removedKeys: [ItemKey] = []
        rig.controller.onOwnItemRemoved = { removedKeys.append($0) }
        await rig.controller.start()

        rig.item(spacerID)?.anchor = BarAnchor(
            frame: ScreenRect(x: 1100, y: 1410, width: 24, height: 30), display: BarFixture.main)
        rig.item(groupID)?.anchor = BarAnchor(
            frame: ScreenRect(x: 1200, y: 1410, width: 32, height: 30), display: BarFixture.main)
        rig.item(widgetID)?.anchor = BarAnchor(
            frame: ScreenRect(x: 1300, y: 1410, width: 28, height: 30), display: BarFixture.main)

        #expect(
            rig.controller.ownItemSpans == [
                ItemKey.ownItem(.spacer, id: spacerID): 1100...1124,
                ItemKey.ownItem(.group, id: groupID): 1200...1232,
                ItemKey.ownItem(.widget, id: widgetID): 1300...1328,
            ])

        rig.controller.setWidgetEnabled(false, id: widgetID)
        #expect(rig.controller.ownItemSpans[ItemKey.ownItem(.widget, id: widgetID)] == nil)

        // Refused non-empty group delete must NOT prune profile keys.
        _ = rig.controller.addMember(
            BarFixture.key("a"), toGroup: groupID, reading: BarFixture.namedReading(), running: BarFixture.running)
        rig.mover.canDrag = false
        #expect(rig.controller.removeGroup(groupID) == .cannotPost)
        #expect(removedKeys.isEmpty)

        rig.mover.canDrag = true
        rig.controller.removeSpacer(spacerID)
        #expect(rig.controller.removeGroup(groupID) == nil)
        rig.controller.removeWidget(widgetID)
        #expect(
            removedKeys == [
                ItemKey.ownItem(.spacer, id: spacerID),
                ItemKey.ownItem(.group, id: groupID),
                ItemKey.ownItem(.widget, id: widgetID),
            ])
    }

    @Test(
        "hover ignores isArranging, palette creation skips showEveryZone, and re-enabling widget triggers showEveryZone"
    )
    func hoverArrangingGuardAndZoneExpansionControl() async throws {
        var items = stored()
        items.groups[0].opensOnHover = true
        let rig = Rig(items)
        var hoveredGroups: [UUID] = []
        rig.controller.onGroupHover = { id, _ in hoveredGroups.append(id) }
        await rig.controller.start()

        rig.mover.isArranging = true
        let host = try #require(rig.item(groupID))
        host.onHoverChanged?(true)
        try? await Task.sleep(for: .milliseconds(360))
        #expect(hoveredGroups.isEmpty)

        let shownBefore = rig.zonesShown
        _ = rig.controller.addSpacer(showingZones: false)
        #expect(rig.zonesShown == shownBefore)

        rig.controller.setWidgetEnabled(false, id: widgetID)
        let shownAfterDisable = rig.zonesShown
        rig.controller.setWidgetEnabled(true, id: widgetID)
        #expect(rig.zonesShown == shownAfterDisable + 1)
    }
}
