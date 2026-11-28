import Foundation
import NookBarCore
import Testing

@Suite("Item identity")
struct ItemIdentityTests {
    private func keys(_ identities: [ItemIdentity]) -> [String?] {
        identities.map { $0.stableKey?.text }
    }

    @Test("an app with several items names each by identifier, then description, then title")
    func severalItemsByName() {
        let identities = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.apple.controlcenter", title: "Wi-Fi"),
                ItemReading(bundleIdentifier: "com.apple.controlcenter", title: "85%", description: "Battery"),
                ItemReading(
                    bundleIdentifier: "com.apple.controlcenter", identifier: "sound", title: "Sound",
                    description: "Volume"),
            ], macOS26: false)
        #expect(
            keys(identities) == [
                "com.apple.controlcenter/Wi-Fi", "com.apple.controlcenter/Battery", "com.apple.controlcenter/sound",
            ])
    }

    /// S0's reading of this Mac on 2026-11-04 (G3): seven apps with one item each, five of them unnamed, one with a
    /// description and one with a title, and three unnamed MenuBarAgent groups.
    @Test("S0's reading: every app's only item takes the bundle alone, and MenuBarAgent's items are system items")
    func s0Reading() {
        let agent = "com.apple.MenuBarAgent"
        let readings = [
            ItemReading(bundleIdentifier: agent), ItemReading(bundleIdentifier: agent),
            ItemReading(bundleIdentifier: agent),
            ItemReading(bundleIdentifier: "pl.maketheweb.cleanshotx"),
            ItemReading(bundleIdentifier: "com.codetay.XKey"),
            ItemReading(bundleIdentifier: "com.tunabellysoftware.tgpro"),
            ItemReading(bundleIdentifier: "com.apphousekitchen.aldente-pro"),
            ItemReading(bundleIdentifier: "com.apple.dt.mcp-server", description: "Xcode MCP"),
            ItemReading(bundleIdentifier: "vn.io.lucasvu.switchboard", title: "SB"),
            ItemReading(bundleIdentifier: "com.adguard.mac.adguard"),
        ]
        let identities = ItemIdentity.identities(of: readings, macOS26: false)
        #expect(identities.prefix(3) == [.system(position: 0), .system(position: 1), .system(position: 2)])
        #expect(
            keys(Array(identities.dropFirst(3))) == [
                "pl.maketheweb.cleanshotx", "com.codetay.XKey", "com.tunabellysoftware.tgpro",
                "com.apphousekitchen.aldente-pro", "com.apple.dt.mcp-server", "vn.io.lucasvu.switchboard",
                "com.adguard.mac.adguard",
            ])
    }

    @Test("an app's only item takes its identifier when it has one")
    func onlyItemWithIdentifier() {
        let identities = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.example.app", identifier: "status", title: "12:04")
            ], macOS26: false)
        #expect(keys(identities) == ["com.example.app/status"])
    }

    @Test("two unnamed items of one app are known only by position", .tags(.negative))
    func twoUnnamedItems() {
        let identities = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.example.stats"),
                ItemReading(bundleIdentifier: "com.example.stats"),
            ], macOS26: false)
        #expect(
            identities == [
                .temporary(TemporaryItemKey(bundleIdentifier: "com.example.stats", position: 0)),
                .temporary(TemporaryItemKey(bundleIdentifier: "com.example.stats", position: 1)),
            ])
    }

    @Test("two items of one app with the same title are known only by position", .tags(.negative))
    func sharedTitle() {
        let identities = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.example.app", title: "Status"),
                ItemReading(bundleIdentifier: "com.example.app", title: "Status"),
                ItemReading(bundleIdentifier: "com.example.app", title: "Other"),
            ], macOS26: false)
        #expect(keys(identities) == [nil, nil, "com.example.app/Other"])
        #expect(identities[0] == .temporary(TemporaryItemKey(bundleIdentifier: "com.example.app", position: 0)))
    }

    @Test("an item without a bundle is known only by position", .tags(.negative))
    func noBundle() {
        let identities = ItemIdentity.identities(
            of: [ItemReading(bundleIdentifier: nil, title: "Clock")], macOS26: false)
        #expect(identities == [.temporary(TemporaryItemKey(bundleIdentifier: nil, position: 0))])
    }

    @Test("NookBar's own items go by the identifier NookBar set, never by their app")
    func ownItems() {
        let identities = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: "com.lucasvu-labs.nookbar.icon"),
                ItemReading(bundleIdentifier: "com.lucasvu-labs.nookbar", title: "NookBar"),
            ], macOS26: false)
        #expect(identities[0] == .own("com.lucasvu-labs.nookbar.icon"))
        #expect(identities[1].stableKey?.text == "com.lucasvu-labs.nookbar")
        #expect(identities[0].stableKey == nil)
    }

    @Test("a name loses control and invisible characters and extra spaces, and is cut to fit 256 characters")
    func namesAreCleaned() throws {
        let identities = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.example.app", title: "  Now\u{200B}  Playing\n "),
                ItemReading(bundleIdentifier: "com.example.app", title: String(repeating: "x", count: 10_000)),
            ], macOS26: false)
        #expect(identities[0].stableKey?.text == "com.example.app/Now Playing")
        let long = try #require(identities[1].stableKey)
        #expect(long.text.count == ItemKey.maximumLength)
        #expect(long.text.hasPrefix("com.example.app/xxx"))
    }

    @Test("a key reads back from its text, and refuses an empty bundle, a control character or 257 characters")
    func keyText() throws {
        let key = try #require(ItemKey(text: "com.apple.controlcenter/Wi-Fi/5G"))
        #expect(key.bundleIdentifier == "com.apple.controlcenter")
        #expect(key.name == "Wi-Fi/5G")
        #expect(ItemKey(text: "com.example.app")?.name == nil)
        #expect(ItemKey(text: "/Wi-Fi") == nil)
        #expect(ItemKey(text: "com.example.app/a\u{7}b") == nil)
        #expect(ItemKey(text: "com.example.app/") == nil)
        #expect(ItemKey(text: "com.example.app/" + String(repeating: "x", count: 241)) == nil)
        #expect(ItemKey(text: "com.example.app/" + String(repeating: "x", count: 240)) != nil)
        #expect(ItemKey(bundleIdentifier: "com/example", name: "A") == nil)
    }

    @Test("a key is saved as its text")
    func keyCoding() throws {
        let key = try #require(ItemKey(bundleIdentifier: "com.apple.controlcenter", name: "Wi-Fi"))
        let data = try JSONEncoder().encode([key])
        #expect(String(decoding: data, as: UTF8.self) == #"["com.apple.controlcenter\/Wi-Fi"]"#)
        #expect(try JSONDecoder().decode([ItemKey].self, from: data) == [key])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([ItemKey].self, from: Data(#"["/x"]"#.utf8)) }
    }

    @Test("a key known only by position has no saved form", .tags(.negative))
    func temporaryKeysCannotBeSaved() {
        #expect(!(TemporaryItemKey.self is any Encodable.Type))
        #expect(ItemIdentity.temporary(TemporaryItemKey(bundleIdentifier: "com.x", position: 1)).stableKey == nil)
        #expect(ItemIdentity.system(position: 0).stableKey == nil)
    }

    @Test("a spacer, group button or widget is NookBar's own by its identifier, never another app's item (R5.d)")
    func ownItemsByIdentifier() {
        let id = UUID(uuidString: "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172")!
        let identities = ItemIdentity.identities(
            of: [
                ItemReading(
                    bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: OwnItemKind.spacer.identifier(id)),
                ItemReading(bundleIdentifier: "com.example.notes"),
                ItemReading(
                    bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: OwnItemKind.widget.identifier(id)),
            ], macOS26: false)
        #expect(
            identities == [
                .own("com.lucasvu-labs.nookbar.spacer.6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172"),
                .stable(ItemKey(bundleIdentifier: "com.example.notes")!),
                .own("com.lucasvu-labs.nookbar.widget.6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172"),
            ])
    }

    @Test(
        "R3.b, R3.c: on macOS 27 Control Center and SystemUIServer items keep develop's names: the only item by its bundle, shared names temporary",
        .tags(.negative))
    func macOS27KeepsDevelopsNamesForSystemBundles() {
        let stateA = ItemIdentity.identities(
            of: [ItemReading(bundleIdentifier: "com.apple.systemuiserver", description: "Battery 80%")], macOS26: false)
        let stateB = ItemIdentity.identities(
            of: [ItemReading(bundleIdentifier: "com.apple.systemuiserver", description: "Battery 79%")], macOS26: false)
        #expect(stateA == stateB)
        #expect(stateA.first?.stableKey?.text == "com.apple.systemuiserver")
        let shared = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.apple.controlcenter", title: "Focus"),
                ItemReading(bundleIdentifier: "com.apple.controlcenter", title: "Focus"),
            ], macOS26: false)
        #expect(
            shared == [
                .temporary(TemporaryItemKey(bundleIdentifier: "com.apple.controlcenter", position: 0)),
                .temporary(TemporaryItemKey(bundleIdentifier: "com.apple.controlcenter", position: 1)),
            ])
        let described = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.wifi"),
                ItemReading(bundleIdentifier: "com.apple.controlcenter", description: "Control Center"),
            ], macOS26: false)
        #expect(described[1].stableKey?.text == "com.apple.controlcenter/Control Center")
        #expect(!LockedItems.isLocked(described[1], macOS26: false))
    }

    @Test("R4: on macOS 26 Control Center and SystemUIServer items are named by their identifier alone")
    func macOS26NamesSystemBundleItemsByIdentifier() {
        let readings = [
            ItemReading(bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: "com.lucasvu-labs.nookbar.icon"),
            ItemReading(bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.wifi"),
            ItemReading(bundleIdentifier: "com.apple.controlcenter", title: "Wi-Fi"),
            ItemReading(bundleIdentifier: "com.apple.controlcenter", description: "Trung tâm điều khiển"),
            ItemReading(bundleIdentifier: "com.apple.systemuiserver", description: "Battery 80%"),
            ItemReading(bundleIdentifier: "com.example.app", title: "One"),
            ItemReading(bundleIdentifier: "com.example.app", title: "One"),
        ]
        let identities = ItemIdentity.identities(of: readings, macOS26: true)
        #expect(identities[0] == .own("com.lucasvu-labs.nookbar.icon"))
        #expect(identities[1].stableKey?.text == "com.apple.controlcenter/com.apple.menuextra.wifi")
        // R4.c: no identifier, so known only by its position and locked, whatever its title or localized description.
        #expect(identities[2] == .system(position: 2))
        #expect(identities[3] == .system(position: 3))
        #expect(LockedItems.isLocked(identities[3], macOS26: true))
        // SystemUIServer's only item keeps its bundle key, as develop saved it.
        #expect(identities[4].stableKey?.text == "com.apple.systemuiserver")
        // A third-party app keeps develop's rules: a shared name is temporary.
        #expect(
            Array(identities[5...]) == [
                .temporary(TemporaryItemKey(bundleIdentifier: "com.example.app", position: 5)),
                .temporary(TemporaryItemKey(bundleIdentifier: "com.example.app", position: 6)),
            ])
        let duplicates = ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.focus"),
                ItemReading(bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.focus"),
            ], macOS26: true)
        #expect(duplicates == [.system(position: 0), .system(position: 1)])
    }
}
