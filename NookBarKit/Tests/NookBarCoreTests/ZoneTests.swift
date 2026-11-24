import Foundation
import NookBarCore
import Testing

@Suite("Zones")
struct ZoneTests {
    @Test("NookBar starts with every zone shown")
    func startsShown() {
        let visibility = ZoneVisibility.atLaunch
        #expect(Zone.allCases.allSatisfy(visibility.isShown))
    }

    @Test("showing Always hidden shows Hidden too, and hiding Hidden hides Always hidden too")
    func alwaysHiddenSitsBehindHidden() {
        var visibility = ZoneVisibility.collapsed
        #expect(!visibility.isShown(.hidden))
        visibility.show(.alwaysHidden)
        #expect(visibility == .allShown)
        visibility.hide(.hidden)
        #expect(visibility == .collapsed)
    }

    @Test("toggling Hidden leaves Always hidden closed, and Visible is always shown")
    func toggle() {
        var visibility = ZoneVisibility.collapsed
        visibility.toggle(.hidden)
        #expect(visibility.isShown(.hidden))
        #expect(!visibility.isShown(.alwaysHidden))
        visibility.hide(.visible)
        #expect(visibility.isShown(.visible))
        visibility.toggle(.alwaysHidden)
        #expect(visibility == .allShown)
        visibility.toggle(.alwaysHidden)
        #expect(visibility.isShown(.hidden))
        #expect(!visibility.isShown(.alwaysHidden))
    }

    @Test("the bar reads, left to right: each divider, Hidden's filler, each extension, then NookBar's icon")
    func controlOrder() {
        #expect(
            ControlItem.allCases == [
                .alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenFiller, .hiddenExtension, .icon,
            ])
        #expect(Zone.alwaysHidden.rawValue == "always-hidden")
    }

    @Test("NookBar creates its items right to left, the icon first, so that each new one lands left of the one before")
    func creationOrder() {
        #expect(
            ControlItem.creationOrder == [
                .icon, .hiddenExtension, .hiddenFiller, .hiddenDivider, .alwaysHiddenExtension, .alwaysHiddenDivider,
            ])
    }

    @Test("each item's identifier, the zone it closes, and whether it is an extension")
    func controlFacts() {
        #expect(
            ControlItem.allCases.map(\.identifier) == [
                "com.lucasvu-labs.nookbar.always-hidden-divider", "com.lucasvu-labs.nookbar.always-hidden-extension",
                "com.lucasvu-labs.nookbar.hidden-divider", "com.lucasvu-labs.nookbar.hidden-filler",
                "com.lucasvu-labs.nookbar.hidden-extension", "com.lucasvu-labs.nookbar.icon",
            ])
        #expect(ControlItem.allCases.map(\.zone) == [.alwaysHidden, .alwaysHidden, .hidden, .hidden, .hidden, nil])
        #expect(ControlItem.allCases.map(\.isExtension) == [false, true, false, false, true, false])
        #expect(ControlItem.divider(of: .hidden) == .hiddenDivider)
        #expect(ControlItem.divider(of: .alwaysHidden) == .alwaysHiddenDivider)
        #expect(ControlItem.extensionItem(of: .hidden) == .hiddenExtension)
        #expect(ControlItem.extensionItem(of: .alwaysHidden) == .alwaysHiddenExtension)
        #expect(ControlItem.divider(of: .visible) == nil)
        #expect(ControlItem.extensionItem(of: .visible) == nil)
        #expect(ControlItem(.own("com.lucasvu-labs.nookbar.hidden-extension")) == .hiddenExtension)
    }

    @Test("the zones are saved by name and read back; a hand-edited file reads safely", .tags(.negative))
    func codable() throws {
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        let data = try JSONEncoder().encode(hiddenShown)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Bool])
        #expect(object == ["hidden": true, "alwaysHidden": false])
        #expect(try JSONDecoder().decode(ZoneVisibility.self, from: data) == hiddenShown)
        #expect(try JSONDecoder().decode(ZoneVisibility.self, from: Data("{}".utf8)) == .collapsed)
        let behind = Data(#"{"hidden": false, "alwaysHidden": true}"#.utf8)
        #expect(try JSONDecoder().decode(ZoneVisibility.self, from: behind) == .allShown)
    }

    #if DEBUG
        @Test("Debug concealer allow-list adds MenuBarAgent raw codes 0...8 and named system identifiers")
        func systemMenuBarItems() {
            let items: [(bundleID: String, identifier: String?)] = [
                ("com.apple.MenuBarAgent", nil),
                ("com.apple.controlcenter", "com.apple.menuextra.clock"),
                ("com.apple.systemuiserver", "com.apple.menuextra.clock"),
                ("com.apple.systemuiserver", ""),
                ("com.apple.systemuiserver", "com.apple.menuextra.appleuser"),
                ("com.example.other", "ignored"),
            ]
            #expect(
                SystemMenuBarItems.allowed(from: items) == [
                    "battery",
                    "bluetooth",
                    "clock",
                    "com.apple.menuextra.appleuser",
                    "com.apple.menuextra.clock",
                    "displays",
                    "keyboard",
                    "primaryBentoBox",
                    "screenMirroring",
                    "volume",
                    "wifi",
                ])
            #expect(SystemMenuBarItems.allowedRawValues(from: items) == Array(0...8))
            #expect(SystemMenuBarItems.allowedBundles(from: items).contains("com.apple.Spotlight"))
        }

        @Test(
            "Debug concealer allow-list is empty when no MenuBarAgent or named system owner appears", .tags(.negative))
        func systemMenuBarItemsEmpty() {
            let items: [(bundleID: String, identifier: String?)] = [
                ("com.example.other", "id"),
                ("com.apple.controlcenter", nil),
                ("com.apple.systemuiserver", ""),
            ]
            #expect(SystemMenuBarItems.allowed(from: items).isEmpty)
            #expect(SystemMenuBarItems.allowedRawValues(from: items).isEmpty)
            #expect(SystemMenuBarItems.allowedBundles(from: items).isEmpty)
        }
    #endif
}
