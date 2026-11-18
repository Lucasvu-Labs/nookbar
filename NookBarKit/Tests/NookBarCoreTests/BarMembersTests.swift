import Foundation
import NookBarCore
import Testing

/// A full reading of a bar like this Mac's, left to right: x in Always hidden; the always-hidden pair; in Hidden a system
/// item, h1, an item known only by position and h2; the hidden pair; the icon; a and the clock in Visible.
enum SecondaryBarFixture {
    static let own = "com.lucasvu-labs.nookbar"

    static func key(_ name: String) -> ItemKey {
        guard let key = ItemKey(text: "com.example." + name) else { preconditionFailure(name) }
        return key
    }

    static func item(
        _ bundle: String?, x: Double, width: Double = 24, identifier: String? = nil, app: String = "App"
    ) -> ScannedItem {
        ScannedItem(
            reading: ItemReading(
                bundleIdentifier: bundle, identifier: identifier,
                frame: ScreenRect(x: x, y: 3, width: width, height: 24)),
            appName: app)
    }

    static func control(_ control: ControlItem, x: Double) -> ScannedItem {
        item(own, x: x, width: control == .icon ? 24 : control.isExtension ? 0 : 1, identifier: control.identifier)
    }

    static let items: [ScannedItem] = [
        item("com.example.x", x: 600, app: "X"),
        control(.alwaysHiddenDivider, x: 630),
        control(.alwaysHiddenExtension, x: 640),
        item("com.apple.MenuBarAgent", x: 650, width: 30),
        item("com.example.h1", x: 690, width: 22, app: "H1"),
        item(nil, x: 720),
        item("com.example.h2", x: 750, width: 30, app: "H2"),
        control(.hiddenDivider, x: 790),
        control(.hiddenExtension, x: 800),
        control(.icon, x: 820),
        item("com.example.a", x: 850, app: "A"),
        item("com.apple.MenuBarAgent", x: 890, width: 60),
    ]

    static func reading(_ items: [ScannedItem] = items) -> MenuBarReading {
        MenuBarReading(
            scan: MenuBarScan(trusted: true, apps: [], items: items), readAt: .now,
            readDate: Date(timeIntervalSince1970: 1_800_000_000))
    }

    static let running: Set<String> = ["com.example.x", "com.example.h1", "com.example.h2", "com.example.a", own]
}

@Suite("Secondary bar members")
struct BarMembersTests {
    private typealias Fixture = SecondaryBarFixture

    @Test("a click that would show Hidden lists Hidden's named items left to right, with their zone and width")
    func hiddenMembers() {
        let members = BarMembers.members(in: [.hidden], reading: Fixture.reading(), running: Fixture.running)
        #expect(
            members == [
                BarMember(key: Fixture.key("h1"), appName: "H1", zone: .hidden, width: 22),
                BarMember(key: Fixture.key("h2"), appName: "H2", zone: .hidden, width: 30),
            ])
    }

    @Test("an Option-click lists Always hidden's items first, then Hidden's")
    func alwaysHiddenMembers() {
        let members = BarMembers.members(
            in: [.alwaysHidden, .hidden], reading: Fixture.reading(), running: Fixture.running)
        #expect(members.map(\.key) == [Fixture.key("x"), Fixture.key("h1"), Fixture.key("h2")])
        #expect(members.first?.zone == .alwaysHidden)
    }

    @Test("system items, items known only by position and items of apps that quit are left out (Q4)", .tags(.negative))
    func leftOut() {
        let members = BarMembers.members(
            in: [.hidden], reading: Fixture.reading(), running: Fixture.running.subtracting(["com.example.h2"]))
        #expect(members.map(\.key) == [Fixture.key("h1")])
        #expect(BarMembers.members(in: [.hidden], reading: nil, running: Fixture.running).isEmpty)
    }

    @Test("a reading without NookBar's dividers lists nothing", .tags(.negative))
    func noDividers() {
        let reading = Fixture.reading(Fixture.items.filter { $0.reading.identifier == nil })
        #expect(BarMembers.members(in: [.hidden], reading: reading, running: Fixture.running).isEmpty)
    }

    @Test("a group lists its members present in the reading, left to right, each in the zone it was read in")
    func groupMembers() {
        let group = ItemGroup(
            name: "Work",
            members: [
                GroupMember(key: Fixture.key("a"), previousZone: .visible),
                GroupMember(key: Fixture.key("h2"), previousZone: .visible),
                GroupMember(key: Fixture.key("gone"), previousZone: .hidden),
            ])
        let members = BarMembers.members(of: group, reading: Fixture.reading(), running: Fixture.running)
        #expect(members.map(\.key) == [Fixture.key("h2"), Fixture.key("a")])
        #expect(members.map(\.zone) == [.hidden, .visible])
    }

    @Test("a reading with every zone shown places the zones even with an item known only by position (Q2)")
    func placesEveryZone() {
        #expect(Fixture.reading().placesEveryZone(mainMenuBarOnScreen: true))
    }

    @Test("a reading with a zone collapsed, the menu bar off screen or no dividers does not", .tags(.negative))
    func doesNotPlaceEveryZone() {
        let collapsed = MenuBarReading(
            scan: MenuBarScan(trusted: true, apps: [], items: Fixture.items), readAt: .now,
            readDate: Date(timeIntervalSince1970: 1_800_000_000), zonesShown: false)
        #expect(!collapsed.placesEveryZone(mainMenuBarOnScreen: true))
        #expect(!Fixture.reading().placesEveryZone(mainMenuBarOnScreen: false))
        let noDividers = Fixture.reading(Fixture.items.filter { $0.reading.identifier == nil })
        #expect(!noDividers.placesEveryZone(mainMenuBarOnScreen: true))
    }

    @Test("multi-item apps preserve their itemName on BarMember (SPEC-006 R1)")
    func multiItemName() {
        let items = [
            Fixture.control(.alwaysHiddenDivider, x: 500),
            Fixture.control(.alwaysHiddenExtension, x: 510),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.example.stats", identifier: "CPU",
                    frame: ScreenRect(x: 600, y: 3, width: 90, height: 24)),
                appName: "Stats"),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.example.stats", identifier: "MEM",
                    frame: ScreenRect(x: 700, y: 3, width: 80, height: 24)),
                appName: "Stats"),
            Fixture.control(.hiddenDivider, x: 800),
            Fixture.control(.hiddenExtension, x: 810),
            Fixture.control(.icon, x: 830),
        ]
        let members = BarMembers.members(
            in: [.hidden], reading: Fixture.reading(items), running: ["com.example.stats"])
        #expect(members.map(\.itemName) == ["CPU", "MEM"])
        #expect(members.map(\.appName) == ["Stats", "Stats"])
    }

    @Test(
        "BarMembers excludes spacers and disabled widgets, includes enabled groups and widgets in hidden zones, and honors group member order (SPEC-001 R2.b, R4.a, R4.b)"
    )
    func ownItemsAndGroupMemberOrderInBarMembers() {
        let spacerID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let groupID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let widgetID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let disabledWidgetID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        let ownItems = OwnItems(
            spacers: [Spacer(id: spacerID, width: 24)],
            groups: [
                ItemGroup(
                    id: groupID, name: "Chat", symbol: "bubble.left.and.bubble.right", showsName: true,
                    showsBadge: true,
                    members: [
                        GroupMember(key: Fixture.key("a"), previousZone: .visible),
                        GroupMember(key: Fixture.key("h1"), previousZone: .visible),
                    ])
            ],
            widgets: [
                Widget(id: widgetID, symbol: "magnifyingglass", badge: "Find", action: .quickSearch, isEnabled: true),
                Widget(id: disabledWidgetID, symbol: "bolt", badge: "Off", action: .focusMode, isEnabled: false),
            ])
        let scanItems = [
            Fixture.control(.alwaysHiddenDivider, x: 500),
            Fixture.control(.alwaysHiddenExtension, x: 510),
            Fixture.item(Fixture.own, x: 540, width: 24, identifier: OwnItemKind.spacer.identifier(spacerID)),
            Fixture.item(Fixture.own, x: 580, width: 42, identifier: OwnItemKind.group.identifier(groupID)),
            Fixture.item(Fixture.own, x: 630, width: 38, identifier: OwnItemKind.widget.identifier(widgetID)),
            Fixture.item(Fixture.own, x: 675, width: 30, identifier: OwnItemKind.widget.identifier(disabledWidgetID)),
            Fixture.item("com.example.h1", x: 710, width: 22, app: "H1"),
            Fixture.control(.hiddenDivider, x: 760),
            Fixture.control(.hiddenExtension, x: 770),
            Fixture.control(.icon, x: 790),
            Fixture.item("com.example.a", x: 830, width: 24, app: "A"),
        ]
        let reading = Fixture.reading(scanItems)
        let members = BarMembers.members(
            in: [.hidden], reading: reading, running: Fixture.running, ownItems: ownItems)
        #expect(
            members.map(\.key) == [
                ItemKey.ownItem(.group, id: groupID),
                ItemKey.ownItem(.widget, id: widgetID),
                Fixture.key("h1"),
            ])
        #expect(members.first?.sfSymbol == "bubble.left.and.bubble.right")
        #expect(members.first?.badgeText == "Chat 2")

        var reorderedGroup = ownItems.groups[0]
        reorderedGroup.members = [
            GroupMember(key: Fixture.key("h1"), previousZone: .visible),
            GroupMember(key: Fixture.key("a"), previousZone: .visible),
        ]
        reorderedGroup.moveMember(from: 1, to: 0)
        // Group member order follows `reorderedGroup.members` ([a, h1]) once reordered, NOT raw bar scan order ([h1, a]).
        let groupMembers = BarMembers.members(of: reorderedGroup, reading: reading, running: Fixture.running)
        #expect(groupMembers.map(\.key) == [Fixture.key("a"), Fixture.key("h1")])
    }
}
