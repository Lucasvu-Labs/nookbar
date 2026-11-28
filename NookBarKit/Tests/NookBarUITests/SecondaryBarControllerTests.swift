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
        let apps = FakeRunningApps(BarFixture.targets)
        let pictures = FakePictures()
        let presenter = FakeBarPresenter()
        let time = FakeTime()
        let shown = Shown()
        let controller: SecondaryBarController

        /// Whether every zone shows now.
        final class Shown {
            var value = true
        }
        final class ScreenRecordingState {
            var granted: Bool
            init(_ granted: Bool) { self.granted = granted }
        }
        let screenRecordingState: ScreenRecordingState
        var log: [String] { presenter.log ?? [] }

        init(
            accessibility: Bool = true, screenRecording: Bool = true, pictures on: Bool = false,
            itemPicturesChosen: Bool? = true,
            menusEnd: Double? = 700,
            mainWidth: Double = 2560, replies: [MenuBarScan] = [BarFixture.scan(BarFixture.leasedItems())],
            ownItems: OwnItems = OwnItems()
        ) {
            screenRecordingState = ScreenRecordingState(screenRecording)
            var stored = NookBarSettings.defaults
            stored.secondaryBar.itemPictures = on
            stored.secondaryBar.itemPicturesChosen = itemPicturesChosen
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
            let recorder = screenRecordingState
            let apps = apps
            controller = SecondaryBarController(
                settings: settings, zones: zones, delegator: delegator, scanner: scanner,
                apps: apps, pictures: pictures,
                screenRecordingGranted: { recorder.granted }, accessibilityGranted: { accessibility },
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
        // Hidden's leftmost item at x 2100 (460 pt from mainA's right edge -> x 3612 on builtInB) fits right of
        // builtInB's notch (3408.5) and projected menusEnd (3260).
        rig.controller.noteReading(
            BarFixture.reading(BarFixture.items(hiddenStart: 2100)), mainMenuBarOnScreen: true)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(rig.zones.clicks == [.toggleHidden])
        #expect(rig.zones.displays == [BarFixture.keyB])
    }

    @Test(
        "R2.a, R5.a of SPEC-FURL-2026-11-22-003: Hidden 640 pt from the LG's right edge opens the bar on the built-in display"
    )
    func clickBesideTheNotchOpensTheBar() async {
        let rig = TwoDisplays()
        var events: [BarEvent] = []
        rig.controller.onEvent = { events.append($0) }
        rig.controller.noteReading(
            BarFixture.reading(BarFixture.items(hiddenStart: 1920)), mainMenuBarOnScreen: true)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(rig.controller.isOpen(on: BarFixture.keyB))
        #expect(rig.zones.clicks.isEmpty)
        #expect(events.contains(.openedForRoom))
        #expect(
            events.map(\.logLine).contains(
                "Room to show hidden from display 2 of 2: leftmost x 3432, needs x 3456.5: does not fit"))
    }

    @Test(
        "R2.b of SPEC-FURL-2026-11-22-003: Hidden 600 pt from the LG's right edge still opens in the built-in bar",
        .tags(.negative))
    func clickClearOfTheNotchOpensTheZone() async {
        let rig = TwoDisplays()
        rig.controller.noteReading(
            BarFixture.reading(BarFixture.items(hiddenStart: 1960)), mainMenuBarOnScreen: true)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(rig.zones.clicks == [.toggleHidden])
        #expect(!rig.controller.isOpen)
    }

    @Test("R2.c of SPEC-FURL-2026-11-22-003: the hold finds no room on the built-in display within 48 pt of the notch")
    func roomAnswerBesideTheNotch() async {
        let controller = roomController()
        controller.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 1920)), mainMenuBarOnScreen: true)
        #expect(await controller.roomAnswer(on: BarFixture.keyB) == RoomAnswer(hasRoom: false, basis: .reading))
        controller.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 1960)), mainMenuBarOnScreen: true)
        #expect(await controller.roomAnswer(on: BarFixture.keyB) == RoomAnswer(hasRoom: true, basis: .reading))
    }

    @Test("R2.d, R5.b of SPEC-FURL-2026-11-22-003: with no menus' end the built-in display's notch alone opens the bar")
    func clickWithoutMenusEndJudgesTheNotch() async {
        let zones = FakeZoneClicker()
        let controller = roomController(menusEnd: nil, zones: zones)
        var events: [BarEvent] = []
        controller.onEvent = { events.append($0) }
        controller.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 1920)), mainMenuBarOnScreen: true)
        await controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(controller.isOpen(on: BarFixture.keyB))
        #expect(zones.clicks.isEmpty)
        #expect(
            events.map(\.logLine).contains(
                "Room to show hidden from display 2 of 2: leftmost x 3432, needs x 3456.5, notch only: does not fit"))
    }

    @Test(
        "R2.e of SPEC-FURL-2026-11-22-003: with no menus' end a display without a notch opens Hidden as before",
        .tags(.negative))
    func clickWithoutMenusEndOnTheLG() async {
        let zones = FakeZoneClicker()
        let controller = roomController(menusEnd: nil, zones: zones)
        controller.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 1920)), mainMenuBarOnScreen: true)
        await controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorA)
        #expect(zones.clicks == [.toggleHidden])
        #expect(!controller.isOpen)
    }

    @Test("R5.c of SPEC-FURL-2026-11-22-003: a click that cannot judge the room says why and opens Hidden as before")
    func clickRoomNotJudged() async {
        let noReadingZones = FakeZoneClicker()
        let noReading = roomController(zones: noReadingZones)
        var events: [BarEvent] = []
        noReading.onEvent = { events.append($0) }
        await noReading.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(noReadingZones.clicks == [.toggleHidden])
        #expect(
            events.map(\.logLine).contains("Room to show hidden from display 2 of 2: not judged (no full reading)"))
        let noMenus = roomController(menusEnd: nil)
        noMenus.onEvent = { events.append($0) }
        noMenus.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 1920)), mainMenuBarOnScreen: true)
        await noMenus.iconClicked(.toggleHidden, anchor: BarFixture.anchorA)
        #expect(events.map(\.logLine).contains("Room to show hidden from display 1 of 2: not judged (no menus end)"))
        let untrusted = roomController(accessibility: false)
        untrusted.onEvent = { events.append($0) }
        await untrusted.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(
            events.map(\.logLine).contains("Room to show hidden from display 2 of 2: not judged (no accessibility)"))
    }

    @Test(
        "R5.d of SPEC-FURL-2026-11-22-003: with Always open Secondary Bar on, a click writes no room line",
        .tags(.negative))
    func alwaysShowWritesNoRoomLine() async {
        let rig = TwoDisplays()
        var events: [BarEvent] = []
        rig.controller.onEvent = { events.append($0) }
        rig.controller.alwaysShow = true
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(rig.controller.isOpen(on: BarFixture.keyB))
        #expect(!events.map(\.logLine).contains { $0.hasPrefix("Room to show") })
    }

    @Test("R5.e of SPEC-FURL-2026-11-22-003: an Option-click names both zones in its room line")
    func optionClickRoomLine() async {
        let rig = TwoDisplays()
        var events: [BarEvent] = []
        rig.controller.onEvent = { events.append($0) }
        rig.controller.noteReading(
            BarFixture.reading(BarFixture.items(hiddenStart: 1920)), mainMenuBarOnScreen: true)
        await rig.controller.iconClicked(.toggleAlwaysHidden, anchor: BarFixture.anchorB)
        #expect(
            events.map(\.logLine).contains(
                "Room to show always-hidden and hidden from display 2 of 2: leftmost x 3382, needs x 3456.5: does not fit"
            ))
    }

    @Test("R5.f of SPEC-FURL-2026-11-22-003: a click on a display NookBar has no key for names no display")
    func roomLineWithoutADisplay() async {
        let rig = Rig(menusEnd: 700)
        var events: [BarEvent] = []
        rig.controller.onEvent = { events.append($0) }
        rig.noteFullReading(hiddenStart: 650)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(events.map(\.logLine).contains("Room to show hidden: leftmost x 650, needs x 708: does not fit"))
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

    /// SEARCH-08 (SPEC-FURL-2026-11-21-005): a look at 139 running apps took 12 ms each time Quick Search opened.
    @Test("R1.a, R1.b of SPEC-FURL-2026-11-21-005: the running apps come from the bundles kept, with no new look")
    func runningFromKeptBundles() {
        let rig = Rig()
        rig.noteFullReading()
        for _ in 0..<3 {
            #expect(rig.controller.running == BarFixture.running)
        }
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        #expect(rig.controller.members.map(\.key) == [BarFixture.key("h1"), BarFixture.key("h2")])
        #expect(rig.apps.looks == 0)
        // R1.b: an app that quit leaves the set once the list of running apps changed.
        rig.apps.targets.removeAll { $0.bundleIdentifier == "com.example.h2" }
        #expect(rig.controller.running == BarFixture.running.subtracting(["com.example.h2"]))
        #expect(rig.apps.looks == 0)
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

    @Test(
        "R3.i of SPEC-FURL-2026-11-21-001: a click that would show Hidden with compact Always hidden counts the item that shows with it"
    )
    func iconCountsCompactAlwaysHidden() async {
        // Hidden starts at x 730, right of the menus' end at 700 with the margin; Always hidden's item sits at x 680.
        let fits = Rig(menusEnd: 700)
        fits.noteFullReading(hiddenStart: 730)
        await fits.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(fits.zones.clicks == [.toggleHidden])
        let compact = Rig(menusEnd: 700)
        compact.zones.alwaysHiddenIsEmpty = true
        compact.noteFullReading(hiddenStart: 730)
        await compact.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(compact.zones.clicks.isEmpty)
        #expect(compact.controller.isOpen)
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
        // R2 of SPEC-FURL-2026-11-19-004: no reading holds the item, so the notice says it is not shown.
        #expect(rig.controller.notice == .notShown(otherDisplay: false))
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

    @Test(
        "waiting on finishPendingCapture keeps launch pictures when launch collapse runs immediately after (SPEC-005 R6.a)"
    )
    func finishPendingCaptureKeepsLaunchPictures() async {
        let rig = Rig(pictures: true)
        rig.pictures.delay = .milliseconds(40)
        rig.noteFullReading()
        await rig.controller.finishPendingCapture(timeout: .milliseconds(500))
        rig.shown.value = false
        #expect(rig.pictures.captures.count == 1)
        #expect(!rig.controller.pictures.isEmpty)
    }

    @Test(
        "finishPendingCapture comes back at its timeout while a capture stalls, so the launch is not held (review F2)",
        .tags(.negative))
    func finishPendingCaptureTimesOut() async {
        let rig = Rig(pictures: true)
        rig.pictures.delay = .seconds(5)
        rig.noteFullReading()
        let clock = ContinuousClock()
        let started = clock.now
        await rig.controller.finishPendingCapture(timeout: .milliseconds(50))
        #expect(clock.now - started < .seconds(1))
        let idle = Rig(pictures: true)
        let idleStarted = clock.now
        await idle.controller.finishPendingCapture(timeout: .seconds(5))
        #expect(clock.now - idleStarted < .seconds(1))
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

    /// A controller on the LG and the built-in display beside it, the front app's menus ending at `menusEnd` on the LG
    /// (R2 of SPEC-FURL-2026-11-20-003).
    private func roomController(
        menusEnd: Double? = 400, accessibility: Bool = true, zones: FakeZoneClicker = FakeZoneClicker()
    ) -> SecondaryBarController {
        let time = FakeTime()
        let displays = [BarFixture.mainA, BarFixture.builtInB]
        let delegator = ClickDelegator(
            zones: FakeLeases(), scanner: FakeClickScanner([]), apps: FakeRunningApps(BarFixture.targets),
            clicker: FakeClicker(), conditions: FakeDragConditions(), windows: FakeMenuWindows(),
            displays: { displays }, accessibilityGranted: { accessibility }, menuBarOwner: { 42 },
            now: { time.now() }, sleep: { try await time.sleep($0) })
        return SecondaryBarController(
            settings: FakeSettingsStore(), zones: zones, delegator: delegator,
            scanner: FakeClickScanner([], menusEnd: menusEnd), apps: FakeRunningApps(BarFixture.targets),
            pictures: FakePictures(), screenRecordingGranted: { false }, accessibilityGranted: { accessibility },
            zonesShown: { true }, menuBarOwner: { 42 }, displays: { displays }, ownItems: { OwnItems() },
            presenter: { FakeBarPresenter() })
    }

    @Test(
        "R2.a of SPEC-FURL-2026-11-20-003: Hidden from x 1700 on the LG has no room right of the built-in display's notch"
    )
    func roomAnswerOnTheBuiltInDisplay() async {
        let controller = roomController()
        controller.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 1700)), mainMenuBarOnScreen: true)
        #expect(await controller.roomAnswer(on: BarFixture.keyB) == RoomAnswer(hasRoom: false, basis: .reading))
    }

    @Test("R2.b of SPEC-FURL-2026-11-20-003: the same reading has room on the LG, its menus ending at x 400")
    func roomAnswerOnTheLG() async {
        let controller = roomController()
        controller.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 1700)), mainMenuBarOnScreen: true)
        #expect(await controller.roomAnswer(on: BarFixture.keyA) == RoomAnswer(hasRoom: true, basis: .reading))
    }

    @Test(
        "R3.i of SPEC-FURL-2026-11-21-001: while Always hidden is compact, the room counts the item it shows left of Hidden"
    )
    func roomAnswerCountsCompactAlwaysHidden() async {
        // Hidden starts at x 430, right of the menus' end at 400 with the margin; Always hidden's item sits at x 380.
        let zones = FakeZoneClicker()
        let controller = roomController(zones: zones)
        controller.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 430)), mainMenuBarOnScreen: true)
        #expect(await controller.roomAnswer(on: BarFixture.keyA) == RoomAnswer(hasRoom: true, basis: .reading))
        zones.alwaysHiddenIsEmpty = true
        #expect(await controller.roomAnswer(on: BarFixture.keyA) == RoomAnswer(hasRoom: false, basis: .reading))
    }

    @Test(
        "R2.c of SPEC-FURL-2026-11-20-003: with no reading, or without Accessibility, the notch alone answers",
        .tags(.negative))
    func roomAnswerWithoutAReading() async {
        let controller = roomController()
        #expect(await controller.roomAnswer(on: BarFixture.keyA) == RoomAnswer(hasRoom: true, basis: .noNotch))
        #expect(await controller.roomAnswer(on: BarFixture.keyB) == RoomAnswer(hasRoom: false, basis: .notch))
        let untrusted = roomController(accessibility: false)
        untrusted.noteReading(BarFixture.reading(BarFixture.items(hiddenStart: 1700)), mainMenuBarOnScreen: true)
        #expect(await untrusted.roomAnswer(on: BarFixture.keyA) == RoomAnswer(hasRoom: true, basis: .noNotch))
        #expect(await controller.roomAnswer(on: nil) == nil)
    }

    @Test(
        "R2.d of SPEC-FURL-2026-11-20-003: with Hidden empty, Visible 691 pt from the LG's right edge has no room on the built-in display",
        .tags(.negative))
    func roomAnswerWithHiddenEmpty() async {
        let controller = roomController()
        let items = [
            BarFixture.control(.alwaysHiddenDivider, x: 1700), BarFixture.control(.alwaysHiddenExtension, x: 1710),
            BarFixture.control(.hiddenDivider, x: 1720), BarFixture.control(.hiddenExtension, x: 1730),
            BarFixture.control(.icon, x: 1840), BarFixture.item("com.example.a", x: 1869, width: 22, app: "A"),
            BarFixture.item("com.apple.MenuBarAgent", x: 1905, width: 60),
        ]
        controller.noteReading(BarFixture.reading(items), mainMenuBarOnScreen: true)
        #expect(await controller.roomAnswer(on: BarFixture.keyB) == RoomAnswer(hasRoom: false, basis: .reading))
        #expect(await controller.roomAnswer(on: BarFixture.keyA) == RoomAnswer(hasRoom: true, basis: .reading))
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

    @Test("auto-enables itemPictures when Screen Recording is granted and user made no manual choice (SPEC-001 R1.a)")
    func autoEnablesWhenGranted() async {
        let rig = Rig(screenRecording: true, pictures: false, itemPicturesChosen: nil)
        rig.noteFullReading()
        #expect(rig.controller.itemPictures)
        #expect(rig.settings.settings.secondaryBar.itemPicturesChosen == nil)
        _ = await waitFor { !rig.controller.pictures.isEmpty && !rig.controller.systemPictures.isEmpty }
        #expect(!rig.controller.pictures.isEmpty)
        #expect(rig.controller.systemPictures.count == 2)
        #expect(rig.pictures.captureRequests.count == 1)
    }

    @Test(
        "reloadSettings auto-enables and triggers capture when Screen Recording becomes granted with a reading (SPEC-001 R1.a)"
    )
    func reloadSettingsAutoEnablesAndCaptures() async {
        let rig = Rig(screenRecording: false, pictures: false, itemPicturesChosen: nil)
        rig.noteFullReading()
        await Task.yield()
        #expect(!rig.controller.itemPictures)
        #expect(rig.pictures.captureRequests.isEmpty)

        rig.screenRecordingState.granted = true
        rig.controller.reloadSettings()
        #expect(rig.controller.itemPictures)
        _ = await waitFor { !rig.controller.pictures.isEmpty }
        #expect(rig.pictures.captureRequests.count == 1)
    }

    @Test(
        "explicitly turning itemPictures off keeps it off and clears systemPictures (SPEC-001 R1.b, R2.c)",
        .tags(.negative))
    func explicitOffStaysOffAndClearsSystem() async {
        let rig = Rig(screenRecording: true, pictures: false, itemPicturesChosen: nil)
        rig.noteFullReading()
        _ = await waitFor { !rig.controller.systemPictures.isEmpty }

        rig.controller.itemPictures = false
        #expect(rig.settings.settings.secondaryBar.itemPicturesChosen == true)
        #expect(rig.controller.pictures.isEmpty)
        #expect(rig.controller.systemPictures.isEmpty)

        rig.noteFullReading()
        rig.controller.reloadSettings()
        await Task.yield()
        #expect(!rig.controller.itemPictures)
        #expect(rig.pictures.captureRequests.count == 1)
    }

    @Test(
        "system-only readings still capture and replace positional systemPictures without leaking into ItemKey map (SPEC-001 R2.a)"
    )
    func systemOnlyCapturesAndReplaces() async {
        let rig = Rig(screenRecording: true, pictures: true)
        let systemOnly1 = BarFixture.reading([
            BarFixture.control(.alwaysHiddenDivider, x: 500),
            BarFixture.control(.alwaysHiddenExtension, x: 510),
            BarFixture.control(.hiddenDivider, x: 600),
            BarFixture.control(.hiddenExtension, x: 610),
            BarFixture.control(.icon, x: 630),
            BarFixture.item("com.apple.MenuBarAgent", x: 700, width: 32),
            BarFixture.item("com.apple.MenuBarAgent", x: 740, width: 88),
        ])
        rig.controller.noteReading(systemOnly1, mainMenuBarOnScreen: true)
        _ = await waitFor { rig.controller.systemPictures.count == 2 }
        #expect(rig.controller.systemPictures[5]?.pointWidth == 32)
        #expect(rig.controller.systemPictures[6]?.pointWidth == 88)
        #expect(rig.controller.pictures.isEmpty)
        // A reading whose positions differ, as after an app opened, gets no system picture rather than another item's.
        #expect(rig.controller.systemPictures(matching: systemOnly1.identities).count == 2)
        let shifted = BarFixture.reading(
            [BarFixture.item("com.example.new", x: 650, identifier: "new", app: "New")] + systemOnly1.items)
        #expect(rig.controller.systemPictures(matching: shifted.identities).isEmpty)
        #expect(rig.controller.systemPictures(matching: nil).isEmpty)

        let systemOnly2 = BarFixture.reading([
            BarFixture.control(.alwaysHiddenDivider, x: 500),
            BarFixture.control(.alwaysHiddenExtension, x: 510),
            BarFixture.control(.hiddenDivider, x: 600),
            BarFixture.control(.hiddenExtension, x: 610),
            BarFixture.control(.icon, x: 630),
            BarFixture.item("com.apple.MenuBarAgent", x: 760, width: 45),
        ])
        rig.controller.noteReading(systemOnly2, mainMenuBarOnScreen: true)
        _ = await waitFor {
            rig.controller.systemPictures.count == 1 && rig.controller.systemPictures[5]?.pointWidth == 45
        }
        #expect(rig.controller.systemPictures[6] == nil)
    }

    @Test("R1.a: wide Retina picture expands cell width up to 220 pt and propagates itemName (SPEC-006 R1)")
    func wideRetinaCellWidthAndItemName() throws {
        let key = try #require(ItemKey(bundleIdentifier: "com.example.stats", name: "CPU"))
        let member = BarMember(key: key, appName: "Stats", zone: .hidden, width: 24, itemName: key.name)
        let retinaWide = ItemPicture(
            png: Data([0x89]), pixelWidth: 166, pixelHeight: 44, pointWidth: 83, pointScale: 2.0,
            hasTransparentBackground: true, glyphsAreLight: true)
        let ultraWide = ItemPicture(
            png: Data([0x89]), pixelWidth: 600, pixelHeight: 44, pointWidth: 300, pointScale: 2.0)

        #expect(SecondaryBarController.cellWidth(for: member, picture: nil) == 24)
        #expect(SecondaryBarController.cellWidth(for: member, picture: retinaWide) == 87)
        #expect(SecondaryBarController.cellWidth(for: member, picture: ultraWide) == 220)

        let cell = BarContent.Cell(
            key: key, appName: "Stats", width: SecondaryBarController.cellWidth(for: member, picture: retinaWide),
            picture: retinaWide, itemName: member.itemName)
        #expect(cell.itemName == "CPU")
        #expect(cell.tooltipText == "Stats – CPU")
    }

    @Test("R3.a: alwaysShow opens Secondary Bar directly on icon and Show/Hide widget without menusEnd or zones.click")
    func alwaysShowOpensDirectly() async {
        let rig = Rig()
        rig.noteFullReading()
        #expect(!rig.controller.alwaysShow)

        rig.controller.alwaysShow = true
        #expect(rig.controller.alwaysShow)
        #expect(rig.settings.settings.secondaryBar.alwaysShow)

        rig.zones.visibility = .collapsed
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.opening == .zones([.hidden]))
        #expect(rig.scanner.menusCalls.isEmpty)
        #expect(rig.zones.clicks.isEmpty)

        // Second click closes Secondary Bar cleanly.
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(!rig.controller.isOpen)

        // Show/Hide widget opens directly too.
        await rig.controller.perform(.toggleHidden, anchor: BarFixture.anchor)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.opening == .zones([.hidden]))
        #expect(rig.zones.clicks.isEmpty)

        // Option-click toggles Always Hidden + Hidden directly.
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        await rig.controller.iconClicked(.toggleAlwaysHidden, anchor: BarFixture.anchor)
        #expect(rig.controller.opening == .zones([.alwaysHidden, .hidden]))
        #expect(rig.scanner.menusCalls.isEmpty)
        #expect(rig.zones.clicks.isEmpty)

        // Turning alwaysShow off resumes RoomCheck.
        rig.controller.close(.escape)
        rig.controller.alwaysShow = false
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(rig.scanner.menusCalls == [42])
    }

    @Test(
        "R3.b: alwaysShow collapses shown zones normally; hover opens auto-dismiss only after 350 ms outside menu bar and panel",
        .tags(.negative))
    func hoverAutoDismissAndCollapse() async {
        // Collapsing already-shown zones still works when alwaysShow == true.
        let rig = Rig(menusEnd: 700)
        rig.noteFullReading(hiddenStart: 650)
        rig.controller.alwaysShow = true
        var hiddenOnly = ZoneVisibility.collapsed
        hiddenOnly.show(.hidden)
        rig.zones.visibility = hiddenOnly
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor)
        #expect(!rig.controller.isOpen)
        #expect(rig.zones.clicks == [.toggleHidden])

        // Hover while pointer stays inside menu bar keeps panel open past 350 ms, then dismisses 350 ms after exit.
        rig.zones.visibility = .collapsed
        rig.controller.notePointerInMenuBar(true)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor, fromHover: true)
        #expect(rig.controller.isOpen)
        try? await Task.sleep(for: .milliseconds(420))
        #expect(rig.controller.isOpen)

        // Moving off menu bar into panel within 350 ms cancels dismiss.
        rig.controller.notePointerInMenuBar(false)
        try? await Task.sleep(for: .milliseconds(100))
        rig.presenter.onPointerHoverChanged?(true)
        try? await Task.sleep(for: .milliseconds(350))
        #expect(rig.controller.isOpen)

        // Leaving panel for 350 ms closes with .hoverExited (verified via HIDE-06 fallback too).
        var closedReasons: [SecondaryBarController.CloseReason] = []
        rig.controller.onEvent = { event in
            if case .closed(let reason) = event {
                closedReasons.append(reason)
            }
        }
        rig.presenter.onPointerHoverChanged?(false)
        #expect(await waitFor(seconds: 2) { !rig.controller.isOpen })
        #expect(closedReasons == [.hoverExited])

        // Re-verify HIDE-06 fallback (`alwaysShow == false`) with hover exit auto-dismiss.
        rig.controller.alwaysShow = false
        rig.controller.notePointerInMenuBar(true)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor, fromHover: true)
        #expect(rig.controller.isOpen)
        rig.controller.notePointerInMenuBar(false)
        #expect(await waitFor(seconds: 2) { !rig.controller.isOpen })

        // Manual click does NOT auto-dismiss on pointer exit.
        rig.controller.notePointerInMenuBar(true)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor, fromHover: false)
        rig.controller.notePointerInMenuBar(false)
        rig.presenter.onPointerHoverChanged?(false)
        try? await Task.sleep(for: .milliseconds(420))
        #expect(rig.controller.isOpen)
    }

    @Test("opening the shelf again while the pointer rests on it keeps it open past the hover delay", .tags(.negative))
    func reopeningKeepsTheHover() async {
        let rig = Rig(menusEnd: 700)
        rig.noteFullReading(hiddenStart: 650)
        rig.controller.alwaysShow = true
        rig.zones.visibility = .collapsed
        rig.controller.notePointerInMenuBar(true)
        await rig.controller.iconClicked(.toggleHidden, anchor: BarFixture.anchor, fromHover: true)
        #expect(rig.controller.isOpen)
        rig.presenter.onPointerHoverChanged?(true)
        rig.controller.notePointerInMenuBar(false)
        // New members while the pointer stays on the shelf, as a reading or a rule brings them.
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor, openedByHover: true)
        try? await Task.sleep(for: .milliseconds(450))
        #expect(rig.controller.isOpen)
    }

    @Test(
        "R4.a/R4.b: iconClicked projects leftmost frame and menusEnd onto target display before checking target notch")
    func multiDisplayNotchProjection() async {
        let zones = FakeZoneClicker()
        let displays = [BarFixture.mainA, BarFixture.builtInB]
        // External mainA (0...2560, no notch) has item frame at x=1688 (right edge 2560 -> 872 from right).
        // On builtInB (2560...4072, notch 3223.5...3408.5), projected leftmost is 4072 - 872 = 3200.
        // menusEnd=600 projects to 2560 + 600 = 3160 (item fits right of menus, yet collides with builtInB's notch!).
        let scanner = FakeClickScanner([], menusEnd: 600)
        var items = BarFixture.items(hiddenStart: 1688)
        items = items.map { item in
            guard item.reading.frame.minX == 1688 else { return item }
            var copy = item
            copy.reading.frame = ScreenRect(x: 1688, y: 3, width: 24, height: 24)
            return copy
        }
        let delegator = ClickDelegator(
            zones: FakeLeases(), scanner: scanner, apps: FakeRunningApps(BarFixture.targets),
            clicker: FakeClicker(), conditions: FakeDragConditions(), windows: FakeMenuWindows(),
            displays: { displays }, accessibilityGranted: { true }, menuBarOwner: { 42 })
        let presenter = FakeBarPresenter()
        let controller = SecondaryBarController(
            settings: FakeSettingsStore(), zones: zones, delegator: delegator, scanner: scanner,
            apps: FakeRunningApps(BarFixture.targets), pictures: FakePictures(),
            screenRecordingGranted: { false }, accessibilityGranted: { true }, zonesShown: { true },
            menuBarOwner: { 42 }, displays: { displays }, ownItems: { OwnItems() }, presenter: { presenter })
        controller.noteReading(BarFixture.reading(items), mainMenuBarOnScreen: true)

        // Click on built-in display (has notch covering 3223.5...3408.5) opens Secondary Bar.
        await controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorB)
        #expect(controller.isOpen(on: BarFixture.keyB))
        #expect(zones.clicks.isEmpty)

        // Click on external display (no notch, 1688 >= 600 + 24) opens zone on external menu bar.
        controller.close(.escape)
        await controller.iconClicked(.toggleHidden, anchor: BarFixture.anchorA)
        #expect(!controller.isOpen)
        #expect(zones.clicks == [.toggleHidden])
    }

    @Test(
        "R4.a/R4.b/R4.c/INV1: Secondary Bar excludes spacers, activates own Group/Widget without CGEvent, expands Always Hidden inline, switches Group filter pills, maps styleLook and auto-dismisses after entering panel unless notice/clicking",
        .tags(.negative))
    func ownItemsAlwaysHiddenToggleGroupFilterStyleAndAutoDismiss() async throws {
        let spacerID = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!
        let groupID = UUID(uuidString: "00000000-0000-0000-0000-000000000012")!
        let widgetID = UUID(uuidString: "00000000-0000-0000-0000-000000000013")!
        let own = OwnItems(
            spacers: [Spacer(id: spacerID, width: 24, style: .line)],
            groups: [
                ItemGroup(
                    id: groupID, name: "Tools", symbol: "folder", showsName: true, showsBadge: true,
                    members: [GroupMember(key: BarFixture.key("a"), previousZone: .visible)])
            ],
            widgets: [Widget(id: widgetID, symbol: "magnifyingglass", badge: "Find", action: .quickSearch)])

        let scanItems: [ScannedItem] = [
            BarFixture.item("com.example.x", x: 600, app: "X"),
            BarFixture.control(.alwaysHiddenDivider, x: 630),
            BarFixture.control(.alwaysHiddenExtension, x: 640),
            BarFixture.item(BarFixture.own, x: 650, width: 24, identifier: OwnItemKind.spacer.identifier(spacerID)),
            BarFixture.item("com.example.h1", x: 680, width: 22, app: "H1"),
            BarFixture.item(BarFixture.own, x: 710, width: 48, identifier: OwnItemKind.group.identifier(groupID)),
            BarFixture.item(BarFixture.own, x: 764, width: 42, identifier: OwnItemKind.widget.identifier(widgetID)),
            BarFixture.control(.hiddenDivider, x: 815),
            BarFixture.control(.hiddenExtension, x: 825),
            BarFixture.control(.icon, x: 840),
            BarFixture.item("com.example.a", x: 870, app: "A"),
        ]
        let rig = Rig(ownItems: own)
        var settings = rig.settings.settings
        settings.appearance.shared = MenuBarStyle(
            fill: .solid(StyleColor(red: 0.12, green: 0.15, blue: 0.22, alpha: 0.9)),
            borderWidth: 1.5, borderColor: .white)
        rig.settings.update(settings)
        var quickSearches = 0
        rig.controller.onQuickSearch = { quickSearches += 1 }
        rig.controller.noteReading(BarFixture.reading(scanItems), mainMenuBarOnScreen: true)

        // R4.a: Open Hidden -> Spacer excluded; H1 + Group + Widget included; AlwaysHiddenToggle offered; styleLook mapped!
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        let firstContent = try #require(rig.presenter.last)
        #expect(
            firstContent.cells.map(\.key) == [
                BarFixture.key("h1"),
                ItemKey.ownItem(.group, id: groupID),
                ItemKey.ownItem(.widget, id: widgetID),
            ])
        #expect(firstContent.cells.dropFirst().first?.sfSymbol == "folder")
        #expect(firstContent.cells.dropFirst().first?.badgeText == "Tools 1")
        #expect(firstContent.alwaysHiddenToggle == BarContent.AlwaysHiddenToggle(isExpanded: false, count: 1))
        #expect(firstContent.groupPills.map(\.id) == [nil, groupID])
        #expect(firstContent.styleLook != nil)
        #expect(firstContent.styleLook?.fill != StyleFill.none)

        // R4.a: Expanding Always Hidden updates the open bar inline to include `x`.
        rig.presenter.onToggleAlwaysHidden?()
        let expandedContent = try #require(rig.presenter.last)
        #expect(expandedContent.alwaysHiddenToggle?.isExpanded == true)
        #expect(expandedContent.cells.first?.key == BarFixture.key("x"))

        // R4.b/INV1: Clicking own Group cell switches inline to group members (`a`) without ClickDelegator, and `All` filter returns!
        await rig.controller.memberClicked(ItemKey.ownItem(.group, id: groupID), button: .left)
        #expect(rig.controller.opening == .group(groupID))
        #expect(rig.presenter.last?.cells.map(\.key) == [BarFixture.key("a")])
        #expect(rig.clicker.clicks.isEmpty)

        rig.presenter.onSelectGroupFilter?(nil)
        #expect(rig.controller.opening == .zones([.alwaysHidden, .hidden]))
        #expect(rig.presenter.last?.cells.first?.key == BarFixture.key("x"))

        // R4.b/INV1: Clicking own Widget cell runs Quick Search action and closes the bar with zero CGEvent clicks.
        await rig.controller.memberClicked(ItemKey.ownItem(.widget, id: widgetID), button: .left)
        #expect(!rig.controller.isOpen)
        #expect(quickSearches == 1)
        #expect(rig.clicker.clicks.isEmpty)

        // R4.b: Click-opened bar does NOT auto-dismiss before pointer enters panel, then DOES auto-dismiss 350 ms after entering and leaving when menuBar.autoCollapse == true!
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor, openedByHover: false)
        rig.presenter.onPointerHoverChanged?(false)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(rig.controller.isOpen)

        rig.presenter.onPointerHoverChanged?(true)
        rig.presenter.onPointerHoverChanged?(false)
        #expect(await waitFor(seconds: 2) { !rig.controller.isOpen })

        // R4.c (neg): When notice != nil, leaving panel after entering does NOT auto-dismiss!
        rig.controller.open(
            .zones([.hidden]), anchor: BarFixture.anchor, notice: .noAccessibility, openedByHover: false)
        rig.presenter.onPointerHoverChanged?(true)
        rig.presenter.onPointerHoverChanged?(false)
        try? await Task.sleep(for: .milliseconds(420))
        #expect(rig.controller.isOpen)
    }

    @Test(
        "SPEC-003 R2.b: openForRuleOverflow opens Secondary Bar when alwaysShow is on and closeRuleOverflow respects group view"
    )
    func ruleOverflowLifecycle() async throws {
        let groupID = UUID()
        let rig = Rig(
            ownItems: OwnItems(
                groups: [
                    ItemGroup(
                        id: groupID, name: "Tools",
                        members: [GroupMember(key: BarFixture.key("a"), previousZone: .visible)])
                ]))
        var events: [BarEvent] = []
        rig.controller.onEvent = { events.append($0) }
        rig.noteFullReading()
        rig.controller.alwaysShow = true

        #expect(await rig.controller.openForRuleOverflow(.hidden))
        #expect(rig.controller.isOpen)
        #expect(rig.controller.opening == .zones([.hidden]))

        // Closing rule overflow closes with .ruleEnded when still showing zones.
        rig.controller.closeRuleOverflow(.hidden)
        #expect(!rig.controller.isOpen)
        #expect(events.last == .closed(.ruleEnded))

        // If user switches Secondary Bar to a group while rule overflow is active, closeRuleOverflow does NOT close the group!
        #expect(await rig.controller.openForRuleOverflow(.alwaysHidden))
        #expect(rig.controller.opening == .zones([.alwaysHidden, .hidden]))
        rig.controller.open(.group(groupID), anchor: BarFixture.anchor)
        #expect(rig.controller.opening == .group(groupID))
        rig.controller.closeRuleOverflow(.alwaysHidden)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.opening == .group(groupID))

        // Manual group view already open is NOT clobbered by background openForRuleOverflow,
        // rule-overflow bar does NOT auto-dismiss on pointer exit, and manual outsideClick notifies onRuleOverflowDismissed!
        #expect(await rig.controller.openForRuleOverflow(.hidden))
        #expect(rig.controller.opening == .group(groupID))

        rig.controller.close(.outsideClick)
        var dismissedNotified = 0
        rig.controller.onRuleOverflowDismissed = { dismissedNotified += 1 }
        var collapseSettings = rig.settings.settings
        collapseSettings.menuBar.autoCollapse = true
        rig.settings.update(collapseSettings)
        #expect(await rig.controller.openForRuleOverflow(.hidden))
        rig.presenter.onPointerHoverChanged?(true)
        rig.presenter.onPointerHoverChanged?(false)
        try? await Task.sleep(for: .milliseconds(420))
        #expect(rig.controller.isOpen)
        #expect(dismissedNotified == 0)

        rig.controller.close(.outsideClick)
        #expect(dismissedNotified == 1)

        // F2 (Round 2):
        // (a) Piggybacking on an already-open manual group notifies onRuleOverflowDismissed on outsideClick.
        dismissedNotified = 0
        rig.controller.open(.group(groupID), anchor: BarFixture.anchor)
        #expect(await rig.controller.openForRuleOverflow(.hidden))
        #expect(rig.controller.opening == .group(groupID))
        rig.controller.close(.outsideClick)
        #expect(dismissedNotified == 1)

        // (b) After Rule 1 opens Secondary Bar and user switches to a group, Rule 2 does NOT clobber the group.
        #expect(await rig.controller.openForRuleOverflow(.hidden))
        rig.controller.open(.group(groupID), anchor: BarFixture.anchor)
        #expect(await rig.controller.openForRuleOverflow(.alwaysHidden))
        #expect(rig.controller.opening == .group(groupID))
        rig.controller.close(.outsideClick)

        // (c) Piggybacking .alwaysHidden onto a manually opened .zones([.hidden]) restores .zones([.hidden]) on closeRuleOverflow.
        rig.controller.open(.zones([.hidden]), anchor: BarFixture.anchor)
        #expect(await rig.controller.openForRuleOverflow(.alwaysHidden))
        #expect(rig.controller.opening == .zones([.alwaysHidden, .hidden]))
        rig.controller.closeRuleOverflow(.alwaysHidden)
        #expect(rig.controller.isOpen)
        #expect(rig.controller.opening == .zones([.hidden]))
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
