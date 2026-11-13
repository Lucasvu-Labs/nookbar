import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The secondary bar's members, pictures, notices and the routing of a click on NookBar's icon (R1, R2, R3, R8, R9,
/// R10), with a recorded window and fakes for everything else.
@MainActor
@Suite("Secondary bar")
struct SecondaryBarControllerTests {
    struct Rig {
        let settings: FakeSettingsStore
        let zones = FakeZoneClicker()
        let leases = FakeLeases()
        let scanner: FakeClickScanner
        let clicker = FakeClicker()
        let pictures = FakePictures()
        let presenter = FakeBarPresenter()
        let time = FakeTime()
        let shown = Shown()
        let controller: SecondaryBarController

        /// Whether every zone shows now.
        final class Shown {
            var value = true
        }
        var log: [String] { presenter.log ?? [] }

        init(
            accessibility: Bool = true, screenRecording: Bool = true, pictures on: Bool = false,
            menusEnd: Double? = 700,
            mainWidth: Double = 2560, replies: [MenuBarScan] = [BarFixture.scan(BarFixture.leasedItems())],
            ownItems: OwnItems = OwnItems()
        ) {
            var stored = NookBarSettings.defaults
            stored.secondaryBar.itemPictures = on
            settings = FakeSettingsStore(stored)
            scanner = FakeClickScanner(replies, menusEnd: menusEnd)
            var main = BarFixture.main
            main.frame.width = mainWidth
            main.visibleFrame.width = mainWidth
            let time = time
            let leases = leases
            let windows = FakeMenuWindows()
            let delegator = ClickDelegator(
                zones: leases, scanner: scanner, apps: FakeRunningApps(BarFixture.targets), clicker: clicker,
                conditions: FakeDragConditions(), windows: windows, displays: { [main] },
                accessibilityGranted: { accessibility }, menuBarOwner: { 42 }, now: { time.now() },
                sleep: { try await time.sleep($0) })
            let presenter = presenter
            let shown = shown
            controller = SecondaryBarController(
                settings: settings, zones: zones, delegator: delegator, scanner: scanner,
                apps: FakeRunningApps(BarFixture.targets), pictures: pictures,
                screenRecordingGranted: { screenRecording }, accessibilityGranted: { accessibility },
                zonesShown: { shown.value }, menuBarOwner: { 42 }, displays: { [main] }, ownItems: { ownItems },
                presenter: { presenter })
        }

        /// Hands the controller a full reading of the bar.
        func noteFullReading(hiddenStart: Double = 650) {
            controller.noteReading(
                BarFixture.reading(BarFixture.items(hiddenStart: hiddenStart)), mainMenuBarOnScreen: true)
        }
    }

    /// A controller on the two displays of slice 10, with one recorded window per display.
    struct TwoDisplays {
        let zones = FakeZoneClicker()
        let controller: SecondaryBarController
        let made = Made()

        final class Made {
            var presenters: [FakeBarPresenter] = []
        }

        init(ownItems: OwnItems = OwnItems()) {
            let time = FakeTime()
            let displays = [BarFixture.mainA, BarFixture.builtInB]
            let delegator = ClickDelegator(
                zones: FakeLeases(), scanner: FakeClickScanner([BarFixture.scan(BarFixture.leasedItems())]),
                apps: FakeRunningApps(BarFixture.targets), clicker: FakeClicker(), conditions: FakeDragConditions(),
                windows: FakeMenuWindows(), displays: { displays }, accessibilityGranted: { true },
                menuBarOwner: { 42 }, now: { time.now() }, sleep: { try await time.sleep($0) })
            let made = made
            controller = SecondaryBarController(
                settings: FakeSettingsStore(), zones: zones, delegator: delegator,
                scanner: FakeClickScanner([], menusEnd: 700), apps: FakeRunningApps(BarFixture.targets),
                pictures: FakePictures(), screenRecordingGranted: { false }, accessibilityGranted: { true },
                zonesShown: { true }, menuBarOwner: { 42 }, displays: { displays }, ownItems: { ownItems },
                presenter: {
                    let presenter = FakeBarPresenter()
                    made.presenters.append(presenter)
                    return presenter
                })
            controller.noteReading(BarFixture.reading(), mainMenuBarOnScreen: true)
        }
    }

    @Test("R5.a: with bars open on both displays, a click on display 1's icon closes its bar alone")
    func barsPerDisplay() async {
        let rig = TwoDisplays()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchorA)
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchorB)
        #expect(rig.made.presenters.count == 2)
        #expect(rig.controller.isOpen(on: BarFixture.keyA))
        #expect(rig.controller.isOpen(on: BarFixture.keyB))
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorA)
        #expect(!rig.controller.isOpen(on: BarFixture.keyA))
        #expect(rig.controller.isOpen(on: BarFixture.keyB))
        #expect(rig.made.presenters.map(\.dismissals) == [1, 0])
        #expect(rig.controller.isOpen)
        #expect(rig.controller.members.map(\.key) == [BarFixture.key("h1"), BarFixture.key("h2")])
        #expect(rig.zones.clicks.isEmpty)
    }

    @Test("R5.b: opening the bar on display 2 leaves display 1's open", .tags(.negative))
    func openingAnotherLeavesTheFirst() {
        let rig = TwoDisplays()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchorA)
        rig.controller.open(.zones([.alwaysHidden, .hidden]), anchor: BarFixture.anchorB)
        #expect(rig.made.presenters.map(\.dismissals) == [0, 0])
        #expect(rig.made.presenters.first?.presented.last?.anchor == BarFixture.anchorA)
        #expect(rig.made.presenters.last?.presented.last?.anchor == BarFixture.anchorB)
    }

    @Test(
        "R5.c: a display change, a Space change, Escape or quitting closes every bar; a click outside one closes it alone",
        .tags(.negative))
    func closingEveryBar() {
        let rig = TwoDisplays()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchorA)
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchorB)
        rig.made.presenters.last?.onDismissRequest?(.outsideClick)
        #expect(rig.controller.isOpen(on: BarFixture.keyA))
        #expect(!rig.controller.isOpen(on: BarFixture.keyB))
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchorB)
        rig.controller.close(.displaysChanged)
        #expect(!rig.controller.isOpen)
        #expect(rig.made.presenters.allSatisfy { $0.dismissals >= 1 })
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchorA)
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchorB)
        rig.made.presenters.first?.onDismissRequest?(.escape)
        #expect(!rig.controller.isOpen)
    }

    @Test("on one display, another group's button switches its bar to that group; the same button closes it (R5)")
    func groupsSwitchOnOneDisplay() {
        let first = UUID()
        let second = UUID()
        let rig = TwoDisplays(
            ownItems: OwnItems(groups: [ItemGroup(id: first, name: "One"), ItemGroup(id: second, name: "Two")]))
        rig.controller.openGroup(first, anchor: BarFixture.anchorA)
        rig.controller.openGroup(second, anchor: BarFixture.anchorB)
        rig.controller.openGroup(second, anchor: BarFixture.anchorA)
        #expect(rig.controller.isOpen(on: BarFixture.keyA))
        #expect(rig.controller.isOpen(on: BarFixture.keyB))
        rig.controller.openGroup(second, anchor: BarFixture.anchorB)
        #expect(!rig.controller.isOpen(on: BarFixture.keyB))
        #expect(rig.controller.isOpen(on: BarFixture.keyA))
        #expect(rig.controller.opening == .group(second))
    }

    @Test("R4: a click on the icon whose items fit reaches the zones with the display it came from")
    func clickCarriesItsDisplay() async {
        let rig = TwoDisplays()
        // Hidden's leftmost item at x 900 fits right of the app menus' end at 700.
        rig.controller.noteReading(
            BarFixture.reading(BarFixture.items(hiddenStart: 900)), mainMenuBarOnScreen: true)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(rig.zones.clicks == [.toggleHidden])
        #expect(rig.zones.displays == [BarFixture.keyB])
    }

    @Test("opening the bar tells Quick Search to close (slice 7, R1)")
    func opensClosesQuickSearch() {
        let rig = Rig()
        var opened = 0
        rig.controller.onOpen = { opened += 1 }
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        #expect(opened == 1)
        rig.controller.close(.quickSearch)
        #expect(!rig.controller.isOpen)
    }

    @Test("the bar opens under its item with Hidden's named members, as wide as their items (R1)")
    func opensWithMembers() {
        let rig = Rig()
        rig.noteFullReading()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.members.map(\.key) == [BarFixture.key("h1"), BarFixture.key("h2")])
        #expect(rig.presenter.last?.cells.map(\.width) == [22, 30])
        #expect(rig.presenter.presented.last?.anchor == BarFixture.anchor)
    }

    @Test("with no full reading the bar opens empty, to say so (R1.b)", .tags(.negative))
    func opensEmpty() {
        let rig = Rig()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        #expect(rig.presenter.last?.cells.isEmpty == true)
    }

    @Test("a click that would show Hidden opens the bar when Hidden's items do not fit (R8.a)")
    func iconOpensTheBar() async {
        let rig = Rig(menusEnd: 700)
        rig.noteFullReading(hiddenStart: 650)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(rig.zones.clicks.isEmpty)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.opening == .zones([.hidden]))
        #expect(rig.scanner.menusCalls == [42])
    }

    @Test("a click that would show Hidden opens it as before when its items fit (R8.b)", .tags(.negative))
    func iconOpensTheZone() async {
        let rig = Rig(menusEnd: 700)
        rig.noteFullReading(hiddenStart: 900)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(rig.zones.clicks == [.toggleHidden])
        #expect(!rig.controller.isOpen)
    }

    @Test("without Accessibility the click opens the zone and asks NookBarScanner nothing (R8.c)", .tags(.negative))
    func iconWithoutAccessibility() async {
        let rig = Rig(accessibility: false)
        rig.noteFullReading(hiddenStart: 650)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(rig.zones.clicks == [.toggleHidden])
        #expect(rig.scanner.menusCalls.isEmpty)
    }

    @Test("no full reading, no menus' end or a collapse: the click goes to the zones as before", .tags(.negative))
    func iconExceptions() async {
        let noReading = Rig()
        await noReading.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(noReading.zones.clicks == [.toggleHidden])
        let noMenus = Rig(menusEnd: nil)
        noMenus.noteFullReading(hiddenStart: 650)
        await noMenus.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(noMenus.zones.clicks == [.toggleHidden])
        let failing = Rig()
        failing.scanner.menusFails = true
        failing.noteFullReading(hiddenStart: 650)
        await failing.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(failing.zones.clicks == [.toggleHidden])
        let collapse = Rig()
        collapse.zones.visibility = .allShown
        collapse.noteFullReading(hiddenStart: 650)
        await collapse.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(collapse.zones.clicks == [.toggleHidden])
        #expect(collapse.scanner.menusCalls.isEmpty)
    }

    @Test("an Option-click that does not fit opens the bar with Always hidden's and Hidden's members")
    func optionClick() async {
        let rig = Rig(menusEnd: 700)
        rig.noteFullReading(hiddenStart: 650)
        await rig.controller.iconClicked(.toggleAlwaysHidden, anchor: BarFixture.anchor)
        #expect(rig.controller.opening == .zones([.alwaysHidden, .hidden]))
        #expect(rig.controller.members.map(\.key) == [BarFixture.key("x"), BarFixture.key("h1"), BarFixture.key("h2")])
    }

    @Test("with the bar open from the icon, the next click closes it and changes no zone (R8.d)")
    func secondClickCloses() async {
        let rig = Rig(menusEnd: 700)
        rig.noteFullReading(hiddenStart: 650)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(!rig.controller.isOpen)
        #expect(rig.presenter.dismissals == 1)
        #expect(rig.zones.clicks.isEmpty)
    }

    @Test("a member's click closes the bar before NookBar clicks the item (R3.a)")
    func memberClick() async {
        let rig = Rig()
        rig.presenter.log = []
        rig.noteFullReading()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        rig.clicker.onClick = { rig.presenter.log?.append("click") }
        await rig.controller.memberClicked(BarFixture.key("h1"), button: .left)
        #expect(!rig.controller.isOpen)
        #expect(rig.log == ["present", "dismiss", "click"])
        #expect(rig.controller.delegator.lastResult == .clicked(.noMenu))
    }

    @Test("without Accessibility the bar stays open and says why (R3.b)", .tags(.negative))
    func memberClickRefused() async {
        let rig = Rig(accessibility: false)
        rig.noteFullReading()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        await rig.controller.memberClicked(BarFixture.key("h1"), button: .left)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.notice == .noAccessibility)
        #expect(rig.presenter.last?.notice == .noAccessibility)
        #expect(rig.presenter.dismissals == 0)
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test("an item that never comes into view reopens the bar with the no-room notice (R3.c)", .tags(.negative))
    func memberClickNoRoom() async {
        let rig = Rig(replies: [BarFixture.scan(BarFixture.collapsedItems())])
        rig.noteFullReading()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        await rig.controller.memberClicked(BarFixture.key("h1"), button: .left)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.notice == .noRoom)
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test("with pictures on and Screen Recording granted, a full reading takes the named items' pictures (R2.a)")
    func pictures() async {
        let rig = Rig(pictures: true)
        rig.noteFullReading()
        _ = await waitFor { !rig.controller.pictures.isEmpty }
        let capture = rig.pictures.captures.first
        #expect(capture?.menuBar == ScreenRect(x: 0, y: 0, width: 2560, height: 30))
        #expect(capture?.frames[BarFixture.key("h1")] == ScreenRect(x: 690, y: 3, width: 22, height: 24))
        #expect(capture?.frames.count == 4)
        #expect(rig.controller.pictures[BarFixture.key("h1")]?.pixelWidth == 44)
    }

    @Test(
        "without Screen Recording, with pictures off, or from a reading with zones collapsed, nothing is captured (R2.b, R2.d)",
        .tags(.negative))
    func noPictures() async {
        for rig in [Rig(screenRecording: false, pictures: true), Rig(pictures: false)] {
            rig.noteFullReading()
            await Task.yield()
            #expect(rig.pictures.captures.isEmpty)
        }
        let collapsed = Rig(pictures: true)
        collapsed.controller.noteReading(BarFixture.reading(zonesShown: false), mainMenuBarOnScreen: true)
        await Task.yield()
        #expect(collapsed.pictures.captures.isEmpty)
    }

    @Test("a capture during which the zones start to collapse is dropped (R2, review F1)", .tags(.negative))
    func captureWhileCollapsing() async {
        let rig = Rig(pictures: true)
        rig.pictures.during = { rig.shown.value = false }
        rig.noteFullReading()
        _ = await waitFor { !rig.pictures.captures.isEmpty }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.pictures.captures.count == 1)
        #expect(rig.controller.pictures.isEmpty)
    }

    @Test("a reading that comes once the zones are collapsing starts no capture (R2, review F1)", .tags(.negative))
    func noCaptureWhileCollapsed() async {
        let rig = Rig(pictures: true)
        rig.shown.value = false
        rig.noteFullReading()
        // A capture would start in a task of its own: give it time to.
        #expect(!(await waitFor(seconds: 0.3) { !rig.pictures.captures.isEmpty }))
        #expect(rig.pictures.captures.isEmpty)
    }

    @Test("a click the user's own collapse stopped does not open the bar again (review F9)", .tags(.negative))
    func interruptedClickStaysClosed() async {
        let rig = Rig()
        rig.leases.dropsLeases = true
        rig.noteFullReading()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        await rig.controller.memberClicked(BarFixture.key("h1"), button: .left)
        #expect(rig.controller.delegator.lastResult == .failed(.interrupted))
        #expect(!rig.controller.isOpen)
        #expect(rig.presenter.presented.count == 1)
    }

    @Test("turning pictures off forgets every picture (INV3)", .tags(.negative))
    func picturesOff() async {
        let rig = Rig(pictures: true)
        rig.noteFullReading()
        _ = await waitFor { !rig.controller.pictures.isEmpty }
        rig.controller.itemPictures = false
        #expect(rig.controller.pictures.isEmpty)
        #expect(!rig.settings.settings.secondaryBar.itemPictures)
    }

    @Test("auto-collapse keeps Hidden on a 3440 pt main display where it fits (R9.a)")
    func wideDisplay() async {
        let rig = Rig(menusEnd: 700, mainWidth: 3440)
        rig.noteFullReading(hiddenStart: 1500)
        #expect(await rig.controller.keepsHiddenShown())
    }

    @Test("a 2560 pt main display collapses as before and asks nothing (R9.b)", .tags(.negative))
    func notWide() async {
        let rig = Rig(menusEnd: 700)
        rig.noteFullReading(hiddenStart: 1500)
        #expect(!(await rig.controller.keepsHiddenShown()))
        #expect(rig.scanner.menusCalls.isEmpty)
    }

    @Test("a widget opens the bar with the hidden zones' members, or runs the icon's click, or opens Settings (R10.a)")
    func widgets() async {
        let rig = Rig()
        rig.noteFullReading(hiddenStart: 900)
        var opened: [SettingsSection?] = []
        rig.controller.onOpenSettings = { opened.append($0) }
        await rig.controller.perform(.secondaryBar, anchor: BarFixture.anchor)
        #expect(rig.controller.opening == .zones([.alwaysHidden, .hidden]))
        #expect(rig.presenter.presented.last?.anchor == BarFixture.anchor)
        rig.controller.close(.outsideClick)
        await rig.controller.perform(.toggleHidden, anchor: BarFixture.anchor)
        #expect(rig.zones.clicks == [.toggleHidden])
        // Focus Mode came with slice 8 (R11.a), Quick Search with R2.a of SPEC-FURL-2026-11-13-004; an action this
        // build does not know opens Settings (R2.c).
        var focus = 0
        var quickSearch = 0
        rig.controller.onFocusMode = { focus += 1 }
        rig.controller.onQuickSearch = { quickSearch += 1 }
        await rig.controller.perform(.focusMode, anchor: BarFixture.anchor)
        #expect(focus == 1)
        await rig.controller.perform(.quickSearch, anchor: BarFixture.anchor)
        await rig.controller.perform(.quickSearch, anchor: BarFixture.anchor)
        #expect(quickSearch == 2)
        await rig.controller.perform(.settings, anchor: BarFixture.anchor)
        await rig.controller.perform(WidgetAction(rawValue: "launch-rocket"), anchor: BarFixture.anchor)
        #expect(opened == [nil, nil])
        #expect(focus == 1)
    }

    @Test("Copy Diagnostics counts the bar's items and the last click (R7.c)")
    func diagnostics() async {
        let items = OwnItems(
            spacers: [Spacer(), Spacer()],
            groups: [ItemGroup(name: "Work", members: [GroupMember(key: BarFixture.key("a"), previousZone: .visible)])],
            widgets: [Widget()])
        let rig = Rig(accessibility: false, ownItems: items)
        rig.noteFullReading()
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        await rig.controller.memberClicked(BarFixture.key("h1"), button: .left)
        #expect(
            rig.controller.diagnostics
                == SecondaryBarDiagnostics(
                    pictures: false, spacers: 2, groups: 1, members: 1, widgets: 1,
                    lastClick: .refused(.noAccessibility)))
    }

    private func waitFor(seconds: Double = 2, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }
}
