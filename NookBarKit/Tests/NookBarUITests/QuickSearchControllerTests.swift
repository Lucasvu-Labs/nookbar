import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Quick Search's window for the tests: what it was asked to show, and whether it is key.
@MainActor
final class FakeQuickSearchPresenter: QuickSearchPresenting {
    var presented: [QuickSearchContent] = []
    var displays: [DisplayMetrics] = []
    var dismissed = 0
    var isKey = false
    var onQuery: ((String) -> Void)?
    var onMove: ((Int) -> Void)?
    var onSelect: ((Int) -> Void)?
    var onActivate: ((ClickButton) -> Void)?
    var onAllowAccessibility: (() -> Void)?
    var onDismissRequest: ((QuickSearchController.CloseReason) -> Void)?

    func present(_ content: QuickSearchContent, on display: DisplayMetrics) {
        presented.append(content)
        displays.append(display)
        isKey = true
    }

    func dismiss() {
        dismissed += 1
        isKey = false
    }

    var last: QuickSearchContent? { presented.last }
}

/// Quick Search (SEARCH-01 to SEARCH-04, SEARCH-11, R1–R4, R6), over the secondary bar's click fakes.
@MainActor
@Suite("Quick Search")
struct QuickSearchControllerTests {
    struct Rig {
        let presenter = FakeQuickSearchPresenter()
        let leases = FakeLeases()
        let clicker = FakeClicker()
        let scanner: FakeClickScanner
        let time = FakeTime()
        let controller: QuickSearchController
        let opened: Opened
        let screen = Screen()

        final class Opened {
            var count = 0
            var needsAccessibility = 0
        }

        /// The display under the pointer, which a test may move.
        final class Screen {
            var display: DisplayMetrics? = BarFixture.main
        }

        init(
            accessibility: Bool = true, recording: Bool = false, unsettled: Bool = false, running: Bool = true,
            replies: [MenuBarScan] = [BarFixture.scan(BarFixture.leasedItems())]
        ) {
            scanner = FakeClickScanner(replies, menusEnd: 700)
            let time = time
            let delegator = ClickDelegator(
                zones: leases, scanner: scanner, apps: FakeRunningApps(BarFixture.targets), clicker: clicker,
                conditions: FakeDragConditions(), windows: FakeMenuWindows(), displays: { [BarFixture.main] },
                accessibilityGranted: { accessibility }, menuBarOwner: { 42 }, recordsClicks: recording,
                now: { time.now() }, sleep: { try await time.sleep($0) })
            let presenter = presenter
            let opened = Opened()
            self.opened = opened
            let reading = BarFixture.reading()
            let screen = screen
            controller = QuickSearchController(
                rows: {
                    QuickSearchRows.rows(reading: reading, running: BarFixture.running, layoutUnsettled: unsettled)
                },
                shortcut: { $0 == BarFixture.key("h1") ? "⌃⌥M" : nil }, pictures: { [:] },
                accessibilityGranted: { accessibility }, isRunning: { _ in running }, delegator: delegator,
                display: { screen.display }, presenter: { presenter })
            controller.onOpen = { opened.count += 1 }
            controller.onNeedsAccessibility = { opened.needsAccessibility += 1 }
        }
    }

    @Test("the shortcut opens the panel as the key window, closes the secondary bar, and activates nothing (R1.a)")
    func opens() {
        let rig = Rig()
        rig.controller.toggle()
        #expect(rig.controller.isOpen)
        #expect(rig.controller.isKey)
        #expect(rig.opened.count == 1)
        #expect(rig.presenter.presented.count == 1)
    }

    @Test("the shortcut again closes it, and the next open starts with an empty query (R1.b, SEARCH-11)")
    func togglesAndForgets() {
        let rig = Rig()
        rig.controller.toggle()
        rig.controller.setQuery("ba")
        rig.controller.toggle()
        #expect(!rig.controller.isOpen)
        #expect(rig.controller.query.isEmpty)
        #expect(rig.presenter.dismissed == 1)
        rig.controller.toggle()
        #expect(rig.presenter.last?.query == "")
    }

    @Test("a Quick Search widget opens the panel and closes it again, and the log says the widget closed it (R2.a)")
    func widgetToggles() {
        let rig = Rig()
        var events: [QuickSearchEvent] = []
        rig.controller.onEvent = { events.append($0) }
        rig.controller.toggle(.widget)
        #expect(rig.controller.isOpen)
        rig.controller.toggle(.widget)
        #expect(!rig.controller.isOpen)
        #expect(events.last == .closed(.widget))
        #expect(events.last?.logLine == "Closed Quick Search (widget)")
    }

    @Test("a change of display closes the panel (R1.e)", .tags(.negative))
    func displayChange() {
        let rig = Rig()
        rig.controller.open()
        rig.controller.close(.displaysChanged)
        #expect(!rig.controller.isOpen)
        #expect(rig.presenter.dismissed == 1)
    }

    @Test("rows are the named items with their zones and shortcuts; the query ranks them (R2, R4.a)")
    func rows() throws {
        let rig = Rig()
        rig.controller.open()
        let rows = try #require(rig.presenter.last?.rows)
        #expect(
            rows.map(\.key) == [BarFixture.key("x"), BarFixture.key("h1"), BarFixture.key("h2"), BarFixture.key("a")])
        #expect(rows[1].zone == .hidden)
        #expect(rows[1].shortcut == "⌃⌥M")
        rig.controller.setQuery("h2")
        #expect(rig.presenter.last?.rows.first?.key == BarFixture.key("h2"))
        #expect(rig.presenter.last?.selection == 0)
    }

    @Test("an unsettled layout shows no zone (R4.c)", .tags(.negative))
    func unsettled() {
        let rig = Rig(unsettled: true)
        rig.controller.open()
        #expect(rig.presenter.last?.rows.allSatisfy { $0.zone == nil } == true)
    }

    @Test("↑ and ↓ move the selection and wrap (R3.a)")
    func moves() {
        let rig = Rig()
        rig.controller.open()
        rig.controller.move(by: 1)
        #expect(rig.controller.selection == 1)
        rig.controller.move(by: -2)
        #expect(rig.controller.selection == 3)
        rig.controller.move(by: 1)
        #expect(rig.controller.selection == 0)
    }

    @Test("Return closes the panel and clicks the selected item left, through the delegated click (R3.b)")
    func returnClicks() async {
        let rig = Rig()
        rig.controller.open()
        rig.controller.select(1)
        await rig.controller.activate(.left)
        #expect(!rig.controller.isOpen)
        #expect(rig.clicker.clicks.map(\.button) == [.left])
    }

    @Test("⌥Return clicks right (R3.c)")
    func optionReturn() async {
        let rig = Rig()
        rig.controller.open()
        rig.controller.select(1)
        await rig.controller.activate(.right)
        #expect(rig.clicker.clicks.map(\.button) == [.right])
    }

    @Test("Return with no row clicks nothing and the panel stays (R3.d)", .tags(.negative))
    func noRow() async {
        let rig = Rig()
        rig.controller.open()
        rig.controller.setQuery("xyz")
        #expect(rig.controller.results.isEmpty)
        await rig.controller.activate(.left)
        #expect(rig.controller.isOpen)
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test("a copy that records its clicks posts nothing; the panel stays and says so (R3.f)", .tags(.negative))
    func recording() async {
        let rig = Rig(recording: true)
        rig.controller.open()
        await rig.controller.activate(.left)
        #expect(rig.clicker.clicks.isEmpty)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.notice == .click(.recording))
    }

    @Test(
        "an item that is gone after the lease is not clicked, and Quick Search opens again with no room (R3.g)",
        .tags(.negative))
    func goneAfterLease() async {
        let rig = Rig(replies: [
            BarFixture.scan(BarFixture.leasedItems().filter { $0.reading.bundleIdentifier != "com.example.h1" })
        ])
        rig.controller.open()
        rig.controller.select(1)
        await rig.controller.activate(.left)
        #expect(rig.clicker.clicks.isEmpty)
        #expect(rig.controller.isOpen)
        // R2 of SPEC-FURL-2026-11-19-004: the reading after the lease lacks the item, so it is not shown.
        #expect(rig.controller.notice == .click(.notShown(otherDisplay: false)))
    }

    @Test("without Accessibility the panel has a notice and no row, and Return clicks nothing (R4.d)", .tags(.negative))
    func noAccessibility() async {
        let rig = Rig(accessibility: false)
        rig.controller.open()
        #expect(rig.presenter.last?.notice == .noAccessibility)
        #expect(rig.presenter.last?.rows.isEmpty == true)
        await rig.controller.activate(.left)
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test("the log has counts and close reasons, never the query or a row (R9)", .tags(.negative))
    func logLines() {
        let rig = Rig()
        var events: [QuickSearchEvent] = []
        rig.controller.onEvent = { events.append($0) }
        rig.controller.open()
        rig.controller.setQuery("h1 Secret")
        rig.controller.close(.escape)
        #expect(events == [.opened(rows: 4), .closed(.escape)])
        #expect(events.map(\.logLine) == ["Opened Quick Search with 4 items", "Closed Quick Search (escape)"])
        #expect(!events.map(\.logLine).joined().contains("Secret"))
    }

    @Test("an item's shortcut press clicks it left, without the panel (R6.a)")
    func itemPress() async {
        let rig = Rig()
        await rig.controller.pressItem(BarFixture.key("h1"))
        #expect(rig.clicker.clicks.map(\.button) == [.left])
        #expect(rig.presenter.presented.isEmpty)
    }

    @Test("a press for an app that does not run does nothing (R6.b)", .tags(.negative))
    func itemNotRunning() async {
        let rig = Rig(running: false)
        await rig.controller.pressItem(BarFixture.key("h1"))
        #expect(rig.clicker.clicks.isEmpty)
        #expect(rig.presenter.presented.isEmpty)
        #expect(rig.opened.needsAccessibility == 0)
    }

    @Test("without Accessibility a press clicks nothing and asks for Settings' Permissions (R6.d)", .tags(.negative))
    func itemWithoutAccessibility() async {
        let rig = Rig(accessibility: false)
        await rig.controller.pressItem(BarFixture.key("h1"))
        #expect(rig.clicker.clicks.isEmpty)
        #expect(rig.presenter.presented.isEmpty)
        #expect(rig.opened.needsAccessibility == 1)
    }

    @Test("the panel stays on the display it opened on while the pointer moves to another (R1)", .tags(.negative))
    func staysOnItsDisplay() throws {
        let rig = Rig()
        rig.controller.open()
        let side = DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 949))
        rig.screen.display = side
        rig.controller.setQuery("h")
        rig.controller.move(by: 1)
        #expect(rig.presenter.displays.allSatisfy { $0 == BarFixture.main })
        rig.controller.close(.escape)
        rig.controller.open()
        #expect(rig.presenter.displays.last == side)
    }

    @Test("an item's shortcut clicks it left without the panel (R6.a)")
    func itemShortcut() async {
        let rig = Rig()
        await rig.controller.click(BarFixture.key("h1"), button: .left)
        #expect(rig.clicker.clicks.map(\.button) == [.left])
        #expect(!rig.controller.isOpen)
    }

    @Test("R4, R6: outside commands see the named items left to right, and none without Accessibility")
    func commandItems() {
        let expected = QuickSearchRows.rows(
            reading: BarFixture.reading(), running: BarFixture.running, layoutUnsettled: false)
        let items = Rig().controller.commandItems()
        #expect(items?.map(\.key) == expected.map(\.key))
        #expect(items?.map(\.name) == expected.map(\.name))
        #expect(Rig(accessibility: false).controller.commandItems() == nil)
    }

    @Test("R2.b, R6: a command's click is delegated as Quick Search's own and opens no panel")
    func commandClick() async {
        let rig = Rig()
        let result = await rig.controller.clickForCommand(BarFixture.key("h1"), button: .right)
        #expect(rig.clicker.clicks.map(\.button) == [.right])
        #expect(rig.presenter.presented.isEmpty)
        #expect(!rig.controller.isOpen)
        #expect(result.map { if case .clicked = $0 { true } else { false } } == true)
    }

    @Test(
        "a command's click refused at once returns its reason and opens no panel; an unlisted key is not found",
        .tags(.negative))
    func commandClickRefused() async {
        let rig = Rig(recording: true)
        #expect(await rig.controller.clickForCommand(BarFixture.key("h1"), button: .left) == .refused(.recording))
        #expect(rig.presenter.presented.isEmpty)
        #expect(rig.clicker.clicks.isEmpty)
        #expect(await Rig().controller.clickForCommand(BarFixture.key("gone"), button: .left) == nil)
    }
}
