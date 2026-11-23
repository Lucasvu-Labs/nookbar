import Foundation
import NookBarCore
import Testing

@Suite("Search match")
struct SearchMatchTests {
    private func row(_ name: String, app: String = "App", fields: [String]? = nil) -> SearchRow {
        let key =
            ItemKey(text: "com.example." + name.filter(\.isLetter).lowercased())
            ?? unwrapped(ItemKey(text: "com.example.x"))
        return SearchRow(key: key, name: name, appName: app, zone: .visible, fields: fields ?? [name, app])
    }

    private func names(_ rows: [SearchRow], _ query: String) -> [String] {
        SearchMatch.rank(rows, query: query).map(\.name)
    }

    @Test("dich finds Dịch: diacritics and đ fold away (R2.a)")
    func diacritics() {
        #expect(names([row("Dịch")], "dich") == ["Dịch"])
        #expect(names([row("Đồng hồ")], "dong") == ["Đồng hồ"])
    }

    @Test("wifi finds Wi‑Fi with a non-breaking hyphen (R2.b)")
    func hyphen() {
        #expect(names([row("Wi\u{2011}Fi")], "wifi") == ["Wi\u{2011}Fi"])
        #expect(names([row("ＷＩＦＩ")], "wifi") == ["ＷＩＦＩ"])
    }

    @Test("zoom finds an item titled Mute through its app's name (R2.c)")
    func appName() {
        #expect(names([row("Mute", app: "Zoom")], "zoom") == ["Mute"])
    }

    @Test("xyz finds nothing (R2.d)", .tags(.negative))
    func noMatch() {
        #expect(names([row("Wi-Fi"), row("Battery")], "xyz").isEmpty)
    }

    @Test("ab does not find Bluetooth Audio: no b after an a (R2.e)", .tags(.negative))
    func order() {
        #expect(names([row("Bluetooth Audio")], "ab").isEmpty)
        #expect(names([row("Bluetooth Audio")], "ba") == ["Bluetooth Audio"])
    }

    @Test("ba puts Battery before Bluetooth Audio, though Bluetooth Audio comes first in the bar (R2.f)")
    func ranking() {
        #expect(names([row("Bluetooth Audio"), row("Battery")], "ba") == ["Battery", "Bluetooth Audio"])
    }

    @Test("an empty or blank query lists every row in menu bar order")
    func emptyQuery() {
        let rows = [row("Zeta"), row("Alpha")]
        #expect(names(rows, "") == ["Zeta", "Alpha"])
        #expect(names(rows, "   ") == ["Zeta", "Alpha"])
    }

    @Test("spaces in the query are ignored, and equal scores keep menu bar order")
    func spacesAndTies() {
        #expect(names([row("Bluetooth Audio")], "blue audio") == ["Bluetooth Audio"])
        #expect(names([row("Clock"), row("Clock")], "clo").count == 2)
    }
}

@Suite("Quick Search rows")
struct QuickSearchRowsTests {
    private typealias Fixture = SecondaryBarFixture

    @Test("rows are other apps' named items left to right with their zones, names and fields (R4.a)")
    func rows() throws {
        var items = Fixture.items
        items[4].reading.title = "Mute"
        items[4].reading.description = "Microphone"
        let rows = QuickSearchRows.rows(
            reading: Fixture.reading(items), running: Fixture.running, layoutUnsettled: false)
        #expect(rows.map(\.key) == [Fixture.key("x"), Fixture.key("h1"), Fixture.key("h2"), Fixture.key("a")])
        #expect(rows.map(\.zone) == [.alwaysHidden, .hidden, .hidden, .visible])
        try #require(rows.count == 4)
        #expect(rows[1].name == "Mute")
        #expect(rows[1].fields == ["Mute", "Microphone", "H1"])
        #expect(rows[2].name == "H2")
        #expect(rows.allSatisfy { $0.showsZone })
    }

    @Test(
        "an unsettled layout shows no zone; positional, system and NookBar's own items have no row (R4.c)",
        .tags(.negative))
    func unsettled() {
        let rows = QuickSearchRows.rows(reading: Fixture.reading(), running: Fixture.running, layoutUnsettled: true)
        #expect(rows.allSatisfy { !$0.showsZone })
        #expect(rows.count == 4)
        #expect(!rows.contains { $0.key.bundleIdentifier == "com.apple.MenuBarAgent" })
    }

    @Test(
        "R6 of slice 12: Shortcuts gets items only while no item of the reading is known only by its place",
        .tags(.negative))
    func allNamed() {
        #expect(!QuickSearchRows.allNamed(in: Fixture.reading()))
        #expect(
            QuickSearchRows.allNamed(in: Fixture.reading(Fixture.items.filter { $0.reading.bundleIdentifier != nil })))
        #expect(!QuickSearchRows.allNamed(in: nil))
    }

    @Test("an app that quit has no row, and no reading gives none", .tags(.negative))
    func notRunning() {
        let running = Fixture.running.subtracting(["com.example.h1"])
        let rows = QuickSearchRows.rows(reading: Fixture.reading(), running: running, layoutUnsettled: false)
        #expect(!rows.map(\.key).contains(Fixture.key("h1")))
        #expect(QuickSearchRows.rows(reading: nil, running: running, layoutUnsettled: false).isEmpty)
    }

    @Test("a row clicks as the secondary bar's member of its zone (D5)")
    func member() throws {
        let rows = QuickSearchRows.rows(reading: Fixture.reading(), running: Fixture.running, layoutUnsettled: true)
        try #require(rows.count == 4)
        #expect(rows[1].member == BarMember(key: Fixture.key("h1"), appName: "H1", zone: .hidden, width: 22))
    }
}
