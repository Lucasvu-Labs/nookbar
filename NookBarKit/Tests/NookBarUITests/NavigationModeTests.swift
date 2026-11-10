import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Navigate the Menu Bar (SEARCH-07; R3 of slice 14) on Quick Search's panel, over the fakes of QuickSearchControllerTests.
@MainActor
@Suite("Navigation mode")
struct NavigationModeTests {
    private typealias Rig = QuickSearchControllerTests.Rig

    /// The rows in the bar's order, as the panel shows them in navigation mode.
    private static var barOrder: [ItemKey] {
        QuickSearchRows.rows(reading: BarFixture.reading(), running: BarFixture.running, layoutUnsettled: false)
            .map(\.key)
    }

    @Test("R3.a: the rows keep the bar's order, the first highlighted; → moves on and wraps from the last to the first")
    func moves() throws {
        let rig = Rig()
        rig.controller.toggleNavigation()
        #expect(rig.controller.isNavigating)
        #expect(rig.controller.results.map(\.key) == Self.barOrder)
        #expect(rig.controller.selection == 0)
        let count = Self.barOrder.count
        try #require(count >= 2)
        for _ in 1..<count {
            rig.controller.move(by: 1)
        }
        #expect(rig.controller.selection == count - 1)
        rig.controller.move(by: 1)
        #expect(rig.controller.selection == 0)
        #expect(rig.presenter.presented.last?.navigation == true)
    }

    @Test("R3.b: Return closes the panel and clicks the highlighted item once; ⌥Return clicks right")
    func activate() async {
        // The second item, which the fake bar places for a click, as Quick Search's own test does.
        let rig = Rig()
        rig.controller.toggleNavigation()
        rig.controller.move(by: 1)
        await rig.controller.activate(.left)
        #expect(!rig.controller.isOpen)
        #expect(rig.clicker.clicks.map(\.button) == [.left])
        let right = Rig()
        right.controller.toggleNavigation()
        right.controller.move(by: 1)
        await right.controller.activate(.right)
        #expect(right.clicker.clicks.map(\.button) == [.right])
    }

    @Test("R3.d: typing keeps the rows that match, in the bar's order, not ranked")
    func filter() {
        let rig = Rig()
        rig.controller.toggleNavigation()
        rig.controller.setQuery("h")
        let rows = QuickSearchRows.rows(
            reading: BarFixture.reading(), running: BarFixture.running, layoutUnsettled: false)
        #expect(rig.controller.results.map(\.key) == SearchMatch.filter(rows, query: "h").map(\.key))
        #expect(
            rig.controller.results.map(\.key) == rows.filter { SearchMatch.score("h", in: $0.fields) != nil }.map(\.key)
        )
    }

    @Test("R3.e: Navigate the Menu Bar is listed in Settings with no shortcut until one is set", .tags(.negative))
    func noDefaultShortcut() {
        #expect(ShortcutAction.actions.last == .navigate)
        #expect(ShortcutBindings.defaults.combo(for: .navigate) == nil)
        #expect(ShortcutAction.navigate.logName == "navigate")
    }

    @Test("R3.f: without Accessibility, Return clicks nothing and the permission notice shows", .tags(.negative))
    func noAccessibility() async {
        let rig = Rig(accessibility: false)
        rig.controller.toggleNavigation()
        await rig.controller.activate(.left)
        #expect(rig.clicker.clicks.isEmpty)
        #expect(rig.controller.notice == .noAccessibility)
    }

    @Test("the log says the navigation mode opened, with a count and no name", .tags(.negative))
    func logLine() {
        let rig = Rig()
        var events: [QuickSearchEvent] = []
        rig.controller.onEvent = { events.append($0) }
        rig.controller.toggleNavigation()
        rig.controller.setQuery("h1 Secret")
        rig.controller.toggleNavigation()
        #expect(events == [.navigationOpened(rows: Self.barOrder.count), .closed(.shortcut)])
        #expect(
            events.map(\.logLine) == [
                "Opened Navigate the Menu Bar with \(Self.barOrder.count) items", "Closed Quick Search (shortcut)",
            ])
    }

    @Test("with no display to show the panel on, the mode does not stay on for a later Quick Search", .tags(.negative))
    func noDisplay() {
        let rig = Rig()
        rig.screen.display = nil
        rig.controller.toggleNavigation()
        #expect(!rig.controller.isOpen)
        #expect(!rig.controller.isNavigating)
        rig.screen.display = BarFixture.main
        rig.controller.open()
        #expect(rig.controller.isOpen && !rig.controller.isNavigating)
    }

    @Test("the shortcut again closes the mode; Quick Search's own open is not navigation", .tags(.negative))
    func toggles() {
        let rig = Rig()
        rig.controller.toggleNavigation()
        rig.controller.toggleNavigation()
        #expect(!rig.controller.isOpen)
        #expect(!rig.controller.isNavigating)
        rig.controller.open()
        #expect(!rig.controller.isNavigating)
    }

    @Test("in navigation mode ← and → move; in Quick Search they stay the field's")
    func arrows() {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        var moves: [Int] = []
        panel.onMove = { moves.append($0) }
        #expect(!panel.handle(#selector(NSResponder.moveRight(_:)), composing: false))
        panel.fill(QuickSearchContent(navigation: true), on: BarFixture.main)
        #expect(panel.handle(#selector(NSResponder.moveRight(_:)), composing: false))
        #expect(panel.handle(#selector(NSResponder.moveLeft(_:)), composing: false))
        #expect(moves == [1, -1])
    }
}
