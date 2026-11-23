import Foundation
import NookBarCore
import Testing

@Suite("NookBar's own items")
struct OwnItemsTests {
    private let id = unwrapped(UUID(uuidString: "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172"))

    private func key(_ text: String) -> ItemKey {
        guard let key = ItemKey(text: text) else { preconditionFailure(text) }
        return key
    }

    @Test("each kind has a fixed autosave prefix and an identifier under NookBar's own prefix (R5, BAR-16)")
    func names() {
        #expect(OwnItemKind.spacer.autosaveName(id) == "NookBarSpacer-6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172")
        #expect(
            OwnItemKind.group.autosaveName(id, suffix: "Test1a2b")
                == "NookBarGroup-6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172Test1a2b")
        #expect(
            OwnItemKind.widget.identifier(id) == "com.lucasvu-labs.nookbar.widget.6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172")
    }

    @Test("spacer widths round to whole points in 8...80 pt and non-finite values default to 16 (SPEC-001 R2.a)")
    func spacerWidths() {
        #expect(SpacerWidth.clamped(44.6) == 45)
        #expect(SpacerWidth.clamped(21.2) == 21)
        #expect(SpacerWidth.clamped(3) == 8)
        #expect(SpacerWidth.clamped(200) == 80)
        #expect(SpacerWidth.clamped(24) == 24)
        #expect(Spacer(id: id, width: 44.6, style: .line).width == 45)
        #expect(Spacer(id: id, width: 44.6, style: .line).style == .line)
    }

    @Test("a spacer width that is not a number is 16 (R5.b)", .tags(.negative))
    func spacerWidthNotANumber() {
        #expect(SpacerWidth.clamped(.nan) == 16)
        #expect(SpacerWidth.clamped(.infinity) == 16)
        #expect(Spacer(id: id, width: .nan).width == 16)
    }

    @Test("a group button shows 3 for 3 present members, nothing for none, 99+ above 99 (R6.d)")
    func groupBadge() {
        #expect(ItemGroup.badge(present: 3) == "3")
        #expect(ItemGroup.badge(present: 99) == "99")
        #expect(ItemGroup.badge(present: 120) == "99+")
    }

    @Test("a group with no present member shows no title (R6.d)", .tags(.negative))
    func emptyGroupBadge() {
        #expect(ItemGroup.badge(present: 0) == "")
    }

    @Test("a name is cut to 32 characters and a widget's text to 12 (R10.b)", .tags(.negative))
    func lengths() {
        #expect(ItemGroup(name: String(repeating: "g", count: 40)).name.count == 32)
        #expect(Widget(badge: "twenty characters!!!").badge == "twenty chara")
    }

    @Test(
        "a widget's symbol outside the list draws as star; Focus Mode and Quick Search run (R11 of slice 8, R2.b and R2.c of SPEC-FURL-2026-11-13-004); unknown actions open Settings"
    )
    func widgetFallbacks() {
        #expect(Widget(symbol: "bolt").drawnSymbol == "bolt")
        #expect(Widget(symbol: "rocket").drawnSymbol == "star")
        #expect(WidgetAction.secondaryBar.effective == .secondaryBar)
        #expect(WidgetAction.quickSearch.effective == .quickSearch)
        #expect(WidgetAction.focusMode.effective == .focusMode)
        #expect(WidgetAction(rawValue: "launch-rocket").effective == .settings)
        #expect(WidgetAction(rawValue: "launch-rocket").rawValue == "launch-rocket")
        #expect(WidgetAction.offered == [.toggleHidden, .secondaryBar, .quickSearch, .focusMode, .settings])
    }

    @Test("a widget an earlier build saved with Quick Search reads as Quick Search and is written back the same (R2.d)")
    func quickSearchFromAnEarlierFile() throws {
        let json = Data(
            #"{"id": "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172", "symbol": "star", "badge": "", "action": "quick-search"}"#
                .utf8)
        let widget = try JSONDecoder().decode(Widget.self, from: json)
        #expect(widget.action == .quickSearch)
        #expect(widget.action.effective == .quickSearch)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(widget)) as? [String: Any]
        #expect(written?["action"] as? String == "quick-search")
    }

    @Test("an item is in one group at most, and the groups count their members together")
    func groupLookup() {
        let work = ItemGroup(name: "Work", members: [GroupMember(key: key("com.example.a"), previousZone: .visible)])
        let play = ItemGroup(name: "Play", members: [GroupMember(key: key("com.example.b"), previousZone: .hidden)])
        let items = OwnItems(groups: [work, play])
        #expect(items.group(containing: key("com.example.b"))?.name == "Play")
        #expect(items.group(containing: key("com.example.c")) == nil)
        #expect(items.memberCount == 2)
    }

    @Test("layout.json reads its values, keeps what it does not know and writes it back (DATA-02)")
    func roundTrip() throws {
        let json = """
            {"spacers": [{"id": "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172", "width": 24, "colour": "red"}],
             "groups": [{"id": "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172", "name": "Work", "icon": "briefcase",
                         "members": [{"key": "com.example.a", "previousZone": "always-hidden", "pinned": true}]}],
             "widgets": [{"id": "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172", "symbol": "rocket", "badge": "Hi",
                          "action": "launch-rocket"}],
             "theme": "dark"}
            """
        let items = try JSONDecoder().decode(OwnItems.self, from: Data(json.utf8))
        #expect(items.spacers.map(\.width) == [24])
        #expect(items.spacers.first?.otherFields == ["colour": .string("red")])
        #expect(items.groups.first?.name == "Work")
        #expect(items.groups.first?.otherFields == ["icon": .string("briefcase")])
        #expect(items.groups.first?.members.first?.key == key("com.example.a"))
        #expect(items.groups.first?.members.first?.previousZone == .alwaysHidden)
        #expect(items.groups.first?.members.first?.otherFields == ["pinned": .bool(true)])
        #expect(items.widgets.first?.symbol == "rocket")
        #expect(items.widgets.first?.action == .unknown("launch-rocket"))
        #expect(items.otherFields == ["theme": .string("dark")])
        let again = try JSONDecoder().decode(OwnItems.self, from: try JSONEncoder().encode(items))
        #expect(again == items)
    }

    @Test("hand-edited values read safely: odd widths, bad keys, unknown zones and missing fields", .tags(.negative))
    func handEdited() throws {
        let json = """
            {"spacers": [{"id": "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172", "width": 20},
                         {"id": "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172", "width": "wide"},
                         {"width": 8}],
             "groups": [{"id": "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172", "name": "Work",
                         "members": [{"key": "", "previousZone": "hidden"},
                                     {"key": "com.example.b", "previousZone": "sideways"}]}],
             "widgets": [{"id": "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172"}]}
            """
        let items = try JSONDecoder().decode(OwnItems.self, from: Data(json.utf8))
        #expect(items.spacers.map(\.width) == [20, 16])
        #expect(items.groups.first?.members.map(\.key) == [key("com.example.b")])
        #expect(items.groups.first?.members.first?.previousZone == .visible)
        #expect(items.widgets.first == Widget(id: id, symbol: "star", badge: "", action: .settings))
    }

    @Test("an empty layout.json reads as no items")
    func empty() throws {
        #expect(try JSONDecoder().decode(OwnItems.self, from: Data("{}".utf8)) == OwnItems())
    }

    @Test(
        "OwnItemKind.parse, ItemKey.ownItem, ItemIdentity.arrangementKey, custom ItemGroup, SpacerStyle, and Widget.isEnabled round-trip (SPEC-001 R1, R2, INV2)"
    )
    func ownItemKeysAndCustomizations() throws {
        let parsed = try #require(OwnItemKind.parse(identifier: OwnItemKind.group.identifier(id)))
        #expect(parsed.kind == .group)
        #expect(parsed.id == id)
        #expect(OwnItemKind.parse(identifier: ControlItem.icon.identifier) == nil)

        let groupKey = ItemKey.ownItem(.group, id: id)
        #expect(groupKey.isOwnItem)
        #expect(groupKey.ownItem?.kind == .group)
        #expect(groupKey.ownItem?.id == id)
        #expect(!key("com.example.a").isOwnItem)

        let ownIdentity = ItemIdentity.own(OwnItemKind.spacer.identifier(id))
        #expect(ownIdentity.stableKey == nil)
        #expect(ownIdentity.arrangementKey == ItemKey.ownItem(.spacer, id: id))
        #expect(ItemIdentity.own(ControlItem.hiddenDivider.identifier).arrangementKey == nil)

        var group = ItemGroup(
            id: id, name: "Work", symbol: "folder", showsName: true, showsBadge: true, opensOnHover: true,
            members: [
                GroupMember(key: key("com.example.a"), previousZone: .visible),
                GroupMember(key: key("com.example.b"), previousZone: .visible),
            ])
        #expect(group.symbol == "folder")
        #expect(group.buttonTitle(present: 2) == "Work 2")
        #expect(group.buttonTitle(present: 0) == "Work")
        group.showsBadge = false
        #expect(group.buttonTitle(present: 2) == "Work")
        group.moveMember(from: 1, to: 0)
        #expect(group.members.map(\.key) == [key("com.example.b"), key("com.example.a")])
        #expect(ItemGroup(name: "Bad", symbol: "not.a.symbol").symbol == ItemGroup.standardSymbol)

        let spacer = Spacer(id: id, width: 48, style: .dot)
        let disabledWidget = Widget(
            id: id, symbol: "magnifyingglass", badge: "Search", action: .quickSearch, isEnabled: false)
        #expect(!disabledWidget.isEnabled)
        #expect(WidgetTemplate.quickSearch.makeWidget(id: id).action == .quickSearch)

        let bundle = OwnItems(spacers: [spacer], groups: [group], widgets: [disabledWidget])
        let data = try JSONEncoder().encode(bundle)
        let decoded = try JSONDecoder().decode(OwnItems.self, from: data)
        #expect(decoded == bundle)
    }
}
