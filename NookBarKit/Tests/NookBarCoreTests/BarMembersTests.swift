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
}
