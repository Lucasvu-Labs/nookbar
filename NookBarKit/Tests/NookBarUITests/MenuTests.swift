import AppKit
import NookBarCore
import NookBarUI
import Testing

@Suite("Menus")
struct MenuTests {
    @Test("the status item menu has Settings… with ⌘, and Quit NookBar with ⌘Q")
    func statusMenuItems() {
        let menu = StatusItemController.makeMenu(openSettings: {}, quit: {})
        let items = menu.items.filter { !$0.isSeparatorItem }
        #expect(items.map(\.title) == ["Settings…", "Quit NookBar"])
        #expect(items.map(\.keyEquivalent) == [",", "q"])
    }

    /// Sends each item's action to its target, as AppKit does on a click; `NSMenu.performActionForItem(at:)` needs an
    /// `NSApp`, which a test process does not have.
    @Test("each status item menu item runs its own action")
    func statusMenuActions() throws {
        var opened = 0
        var quit = 0
        let menu = StatusItemController.makeMenu(openSettings: { opened += 1 }, quit: { quit += 1 })
        for item in menu.items where !item.isSeparatorItem {
            let action = try #require(item.action)
            let target = try #require(item.target as? NSObject)
            _ = target.perform(action, with: item)
        }
        #expect(opened == 1)
        #expect(quit == 1)
    }

    @Test("while Accessibility is missing the menu starts with Allow Accessibility…, which opens Permissions (R8.a)")
    func allowAccessibilityItem() throws {
        var allowed = 0
        let menu = StatusItemController.makeMenu(allowAccessibility: { allowed += 1 }, openSettings: {}, quit: {})
        let items = menu.items.filter { !$0.isSeparatorItem }
        #expect(items.map(\.title) == ["Allow Accessibility…", "Settings…", "Quit NookBar"])
        #expect(menu.items[1].isSeparatorItem)
        let first = try #require(menu.items.first)
        let action = try #require(first.action)
        let target = try #require(first.target as? NSObject)
        _ = target.perform(action, with: first)
        #expect(allowed == 1)
    }

    @Test("with Accessibility granted there is no Allow Accessibility… (R8.b)", .tags(.negative))
    func noAllowAccessibilityItem() {
        let menu = StatusItemController.makeMenu(allowAccessibility: nil, openSettings: {}, quit: {})
        #expect(!menu.items.contains { $0.title == "Allow Accessibility…" })
    }

    @Test(
        "with profiles the menu lists them, the one in use checked, then Focus Mode and Clean Setup (R2.j of slice 8)")
    func profileItems() throws {
        let everyday = UUID()
        let work = UUID()
        var chosen: [UUID] = []
        var focus = 0
        var clean = 0
        func model(_ mode: ProfileMode?) -> ProfileMenu {
            ProfileMenu(
                entries: [
                    ProfileMenu.Entry(id: everyday, name: "Everyday", symbol: "menubar.rectangle", active: true),
                    ProfileMenu.Entry(id: work, name: "Work", symbol: "briefcase", active: false),
                ], mode: mode, choose: { chosen.append($0) }, toggleFocusMode: { focus += 1 },
                cleanSetup: { clean += 1 })
        }
        let menu = StatusItemController.makeMenu(profiles: model(nil), openSettings: {}, quit: {})
        let items = menu.items.filter { !$0.isSeparatorItem }
        try #require(items.count == 6)
        #expect(items.map(\.title) == ["Everyday", "Work", "Focus Mode", "Clean Setup", "Settings…", "Quit NookBar"])
        #expect(items.map(\.state) == [.on, .off, .off, .off, .off, .off])
        #expect(items[1].image != nil)
        for item in items[1...3] {
            let action = try #require(item.action)
            let target = try #require(item.target as? NSObject)
            _ = target.perform(action, with: item)
        }
        #expect(chosen == [work])
        #expect(focus == 1)
        #expect(clean == 1)
        let focused = StatusItemController.makeMenu(profiles: model(.focusMode), openSettings: {}, quit: {})
        #expect(focused.items.first { $0.title == "Focus Mode" }?.state == .on)
        let cleaning = StatusItemController.makeMenu(profiles: model(.cleanSetup), openSettings: {}, quit: {})
        #expect(cleaning.items.contains { $0.title == "End Clean Setup" })
    }

    /// `NSMenuItem()` is titled "NSMenuItem", which is what the menu text of `make snapshots` showed.
    @Test("each main menu item is titled after its menu")
    func mainMenuTitles() {
        let menu = MainMenu.make(openSettings: {})
        #expect(menu.items.map(\.title) == ["NookBar", "Window"])
        #expect(menu.items.map(\.title) == menu.items.map { $0.submenu?.title ?? "" })
    }

    @Test("the main menu gives Settings its key equivalents: ⌘, ⌘W and ⌘Q")
    func mainMenuKeyEquivalents() {
        let menu = MainMenu.make(openSettings: {})
        let keys = menu.items.compactMap(\.submenu).flatMap(\.items).map(\.keyEquivalent)
        #expect(Set(keys).isSuperset(of: [",", "w", "q"]))
    }
}
