import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Delegated clicks on a fake menu bar (BAR-03, BAR-13, R3, R4): no test posts an event or shows a zone for real.
@MainActor
@Suite("Click delegator")
struct ClickDelegatorTests {
    struct Rig {
        let leases = FakeLeases()
        let scanner: FakeClickScanner
        let clicker = FakeClicker()
        let conditions = FakeDragConditions()
        let windows = FakeMenuWindows()
        let time = FakeTime()
        let arranging = Flag()
        let delegator: ClickDelegator

        final class Flag {
            var value = false
        }

        init(
            replies: [MenuBarScan] = [BarFixture.scan(BarFixture.leasedItems())], menusEnd: Double? = 700,
            accessibility: Bool = true, records: Bool = false, targets: [ScanTarget] = BarFixture.targets,
            displays: [DisplayMetrics] = [BarFixture.main], iconDisplay: DisplayKey? = nil
        ) {
            scanner = FakeClickScanner(replies, menusEnd: menusEnd)
            scanner.time = time
            let time = time
            let arranging = arranging
            delegator = ClickDelegator(
                zones: leases, scanner: scanner, apps: FakeRunningApps(targets), clicker: clicker,
                conditions: conditions, windows: windows, displays: { displays },
                accessibilityGranted: { accessibility }, menuBarOwner: { 42 }, isArranging: { arranging.value },
                recordsClicks: records,
                now: { time.now() }, sleep: { try await time.sleep($0) }, iconDisplay: { iconDisplay })
        }
    }

    @Test("a click on a Hidden member leases Hidden, clicks once at the item's centre, and ends the lease (R3.a)")
    func clicks() async {
        let rig = Rig()
        rig.windows.closedBefore = 1
        rig.windows.openReads = 10
        let result = await rig.delegator.click(BarFixture.member("h1"), button: .left)
        #expect(result == .clicked(.menuClosed))
        #expect(rig.leases.begun == [.hidden])
        #expect(rig.clicker.clicks == [FakeClicker.Click(point: ScreenPoint(x: 1512, y: 15), button: .left)])
        #expect(rig.leases.ended == 1)
        #expect(rig.scanner.menusCalls == [42])
        #expect(rig.delegator.lastResult == .clicked(.menuClosed))
    }

    @Test("a right click on an Always hidden member leases Always hidden and clicks with the right button (R3.e)")
    func rightClick() async {
        let rig = Rig()
        _ = await rig.delegator.click(BarFixture.member("h1", zone: .alwaysHidden), button: .right)
        #expect(rig.leases.begun == [.alwaysHidden])
        #expect(rig.clicker.clicks.map(\.button) == [.right])
    }

    @Test("without Accessibility nothing is leased, read or posted (R3.b)", .tags(.negative))
    func noAccessibility() async {
        let rig = Rig(accessibility: false)
        #expect(rig.delegator.refusal() == .noAccessibility)
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .refused(.noAccessibility))
        #expect(rig.leases.begun.isEmpty)
        #expect(rig.scanner.scans == 0)
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test(
        "a copy that records, macOS refusing to post, NookBar's items or a drag block refuse first (R3.f)",
        .tags(.negative))
    func refusals() async {
        let recording = Rig(records: true)
        #expect(await recording.delegator.click(BarFixture.member("h1"), button: .left) == .refused(.recording))
        let cannotPost = Rig()
        cannotPost.clicker.canPost = false
        #expect(await cannotPost.delegator.click(BarFixture.member("h1"), button: .left) == .refused(.cannotPost))
        let zones = Rig()
        zones.leases.canArrange = false
        #expect(await zones.delegator.click(BarFixture.member("h1"), button: .left) == .refused(.zonesProblem))
        let zoom = Rig()
        zoom.conditions.current = DragConditions(zoomOn: true)
        #expect(await zoom.delegator.click(BarFixture.member("h1"), button: .left) == .refused(.blocked(.zoom)))
        for rig in [recording, cannotPost, zones, zoom] {
            #expect(rig.leases.begun.isEmpty)
            #expect(rig.clicker.clicks.isEmpty)
        }
    }

    @Test(
        "with Mission Control open, as WindowManager draws it on macOS 27.2, a click is refused with nothing leased or clicked (R2.e of SPEC-FURL-2026-11-13-003)",
        .tags(.negative))
    func missionControlRefusesAClick() async {
        let rig = Rig()
        let display = ScreenRect(x: 0, y: 0, width: 2560, height: 1440)
        rig.conditions.current = DragConditions(
            windows: [OwnedWindow(bundleIdentifier: "com.apple.WindowManager", layer: 19, bounds: display)],
            displays: [display])
        #expect(
            await rig.delegator.click(BarFixture.member("h1"), button: .left) == .refused(.blocked(.missionControl)))
        #expect(rig.leases.begun.isEmpty)
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test(
        "while NookBar arranges items a click is refused, and one that meets a run before posting fails (review F3)",
        .tags(.negative))
    func arranging() async {
        let busy = Rig()
        busy.arranging.value = true
        #expect(await busy.delegator.click(BarFixture.member("h1"), button: .left) == .refused(.arranging))
        #expect(busy.leases.begun.isEmpty)
        let late = Rig()
        late.scanner.onScan = { late.arranging.value = true }
        #expect(await late.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.arranging))
        #expect(late.clicker.clicks.isEmpty)
        #expect(late.leases.ended == 1)
    }

    @Test(
        "the readings' 0.5 s counts from the zone settling, a slow read of the menus' end included (R3, review F4)",
        .tags(.negative))
    func windowFromSettling() async {
        let rig = Rig(replies: [BarFixture.scan(BarFixture.collapsedItems())])
        rig.scanner.menusDelay = .milliseconds(600)
        // R2 of SPEC-FURL-2026-11-19-004: no reading holds h1, so it is not shown.
        #expect(
            await rig.delegator.click(BarFixture.member("h1"), button: .left)
                == .failed(.notShown(otherDisplay: false)))
        #expect(rig.scanner.scans == 2)
    }

    @Test(
        "an item that never comes into view: at least two readings, no event, the lease ends (R3.c)", .tags(.negative))
    func noRoom() async {
        let rig = Rig(replies: [BarFixture.scan(BarFixture.collapsedItems())])
        // R2 of SPEC-FURL-2026-11-19-004: an item no reading holds is not shown.
        #expect(
            await rig.delegator.click(BarFixture.member("h1"), button: .left)
                == .failed(.notShown(otherDisplay: false)))
        #expect(rig.scanner.scans >= 2)
        #expect(rig.clicker.clicks.isEmpty)
        #expect(rig.leases.ended == 1)
    }

    /// The bar with the Hidden zone shown and h1 read off the main display, where no click can reach it.
    private static func offBar() -> MenuBarScan {
        var items = BarFixture.leasedItems()
        items[2] = BarFixture.item("com.example.h1", x: -600, width: 24, app: "H1")
        return BarFixture.scan(items)
    }

    @Test(
        "R1.a of slice 14: a left click on an item read off the bar asks NookBarScanner to press it once, then watches its menu"
    )
    func pressOffBar() async {
        let rig = Rig(replies: [Self.offBar()])
        rig.scanner.pressOutcome = .pressed
        var outcomes: [PressOutcome] = []
        rig.delegator.onPress = { outcomes.append($0) }
        let result = await rig.delegator.click(BarFixture.member("h1"), button: .left)
        #expect({ if case .clicked = result { true } else { false } }())
        #expect(rig.scanner.presses.count == 1)
        #expect(
            rig.scanner.presses.first?.process
                == BarFixture.targets.first { $0.bundleIdentifier == "com.example.h1" }?.processIdentifier)
        #expect(rig.clicker.clicks.isEmpty)
        #expect(outcomes == [.pressed])
        #expect(outcomes.first?.logLine == "Pressed an item that had no room: pressed")
    }

    @Test(
        "R1.b of slice 14: a press that fails or times out shows no room once and is not tried again", .tags(.negative))
    func pressFails() async {
        for outcome in [PressOutcome.failed(-25204), .timedOut, .notTrusted, .notFound] {
            let rig = Rig(replies: [Self.offBar()])
            rig.scanner.pressOutcome = outcome
            #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.noRoom))
            #expect(rig.scanner.presses.count == 1)
            #expect(rig.leases.ended == 1)
        }
    }

    @Test(
        "R1.c, R1.d, R1.e of slice 14: no press for an item no reading found, a right click, or two processes of its app",
        .tags(.negative))
    func noPress() async {
        let notRead = Rig(replies: [BarFixture.scan(BarFixture.collapsedItems())])
        // R2 of SPEC-FURL-2026-11-19-004: an item no reading found is not shown, with no press.
        #expect(
            await notRead.delegator.click(BarFixture.member("h1"), button: .left)
                == .failed(.notShown(otherDisplay: false)))
        #expect(notRead.scanner.presses.isEmpty)
        let right = Rig(replies: [Self.offBar()])
        right.scanner.pressOutcome = .pressed
        #expect(await right.delegator.click(BarFixture.member("h1"), button: .right) == .failed(.noRoom))
        #expect(right.scanner.presses.isEmpty)
        let twin = ScanTarget(processIdentifier: 99, bundleIdentifier: "com.example.h1", name: "H1")
        let twice = Rig(replies: [Self.offBar()], targets: BarFixture.targets + [twin])
        twice.scanner.pressOutcome = .pressed
        #expect(await twice.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.noRoom))
        #expect(twice.scanner.presses.isEmpty)
    }

    @Test(
        "R1 of slice 14: no press once NookBar starts arranging, or when the user collapses during the last reading",
        .tags(.negative))
    func noPressAfterTheReadings() async {
        let arranging = Rig(replies: [Self.offBar()])
        arranging.scanner.pressOutcome = .pressed
        let flag = arranging.arranging
        arranging.scanner.onScan = { flag.value = true }
        #expect(await arranging.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.arranging))
        #expect(arranging.scanner.presses.isEmpty)
        // The readings run for 0.5 s, one each 100 ms: the user collapses during the last one.
        let last = Int((ClickDelegator.readingWindow / ClickDelegator.readingGap).rounded(.up))
        let collapsed = Rig(replies: [Self.offBar()])
        collapsed.scanner.pressOutcome = .pressed
        let leases = collapsed.leases
        let scanner = collapsed.scanner
        scanner.onScan = { [unowned scanner] in
            if scanner.scans == last {
                leases.userCollapses()
            }
        }
        #expect(await collapsed.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.interrupted))
        #expect(collapsed.scanner.scans == last)
        #expect(collapsed.scanner.presses.isEmpty)
    }

    @Test("an item left of the app menus' end gets no click (R3)", .tags(.negative))
    func underTheMenus() async {
        let rig = Rig(menusEnd: 1510)
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.noRoom))
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test("the item found on the second reading is clicked")
    func secondReading() async {
        let rig = Rig(replies: [
            BarFixture.scan(BarFixture.collapsedItems()), BarFixture.scan(BarFixture.leasedItems()),
        ])
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) != .failed(.noRoom))
        #expect(rig.clicker.clicks.count == 1)
        #expect(rig.scanner.scans >= 2)
    }

    @Test("the user's collapse while the menu is open ends the watch at once (R4.d)", .tags(.negative))
    func userCollapses() async {
        let rig = Rig()
        rig.windows.openReads = 1_000
        rig.clicker.onClick = { [leases = rig.leases] in leases.userCollapses() }
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .clicked(.zonesCollapsed))
        #expect(rig.windows.reads <= 2)
    }

    @Test("the user's collapse before the click posts nothing", .tags(.negative))
    func collapsedBeforeTheClick() async {
        let rig = Rig(replies: [
            BarFixture.scan(BarFixture.collapsedItems()), BarFixture.scan(BarFixture.leasedItems()),
        ])
        rig.leases.settleChecks = 1
        let task = Task { await rig.delegator.click(BarFixture.member("h1"), button: .left) }
        #expect(await until { !rig.leases.begun.isEmpty })
        rig.leases.userCollapses()
        #expect(await task.value == .failed(.interrupted))
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test("with no menu window at all the lease ends after 8 s (R4.b)", .tags(.negative))
    func noMenu() async {
        let rig = Rig()
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .clicked(.noMenu))
        #expect(rig.leases.ended == 1)
    }

    @Test("a hand on the mouse at the click posts nothing and ends the lease", .tags(.negative))
    func mouseInUse() async {
        let rig = Rig()
        rig.clicker.nextError = .mouseInUse
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.mouseInUse))
        #expect(rig.leases.ended == 1)
    }

    @Test("quitting stops a click under way and ends its lease (INV1)", .tags(.negative))
    func stop() async {
        let rig = Rig()
        rig.windows.openReads = 1_000
        let task = Task { await rig.delegator.click(BarFixture.member("h1"), button: .left) }
        #expect(await until { !rig.clicker.clicks.isEmpty })
        rig.delegator.stop()
        #expect(await task.value == .clicked(.stopped))
        #expect(rig.leases.ended == 1)
    }

    @Test("after waiting for an open menu, NookBar reads the bar again and clicks where the item is now")
    func readsAgainAfterAWait() async {
        let moved = BarFixture.leasedItems().map { item -> ScannedItem in
            guard item.reading.bundleIdentifier == "com.example.h1" else { return item }
            var copy = item
            copy.reading.frame = ScreenRect(x: 1520, y: 3, width: 24, height: 24)
            return copy
        }
        let rig = Rig(replies: [BarFixture.scan(BarFixture.leasedItems()), BarFixture.scan(moved)])
        // The refusal check reads first, then the drag check finds a menu open once.
        rig.conditions.queue = [DragConditions(), DragConditions(menuOpen: true)]
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .clicked(.noMenu))
        #expect(rig.clicker.clicks.map(\.point) == [ScreenPoint(x: 1532, y: 15)])
    }

    @Test("an item gone after the wait gets no click", .tags(.negative))
    func goneAfterAWait() async {
        let rig = Rig(replies: [
            BarFixture.scan(BarFixture.leasedItems()), BarFixture.scan(BarFixture.collapsedItems()),
        ])
        // The refusal check reads first, then the drag check finds a menu open once.
        rig.conditions.queue = [DragConditions(), DragConditions(menuOpen: true)]
        // R2 of SPEC-FURL-2026-11-19-004: the reading after the wait lacks h1, so it is not shown.
        #expect(
            await rig.delegator.click(BarFixture.member("h1"), button: .left)
                == .failed(.notShown(otherDisplay: false)))
        #expect(rig.clicker.clicks.isEmpty)
    }

    @Test("R5.a: ClickDelegator repairs outOfOrder controls before leasing and completes click (SPEC-006 R5)")
    func repairsOutOfOrderBeforeLease() async {
        let time = FakeTime()
        let leases = FakeLeases()
        leases.canArrange = false
        leases.isOutOfOrder = true
        var repairRanBeforeLease = false
        let clicker = FakeClicker()
        let delegator = ClickDelegator(
            zones: leases, scanner: FakeClickScanner([BarFixture.scan(BarFixture.leasedItems())], menusEnd: 700),
            apps: FakeRunningApps(BarFixture.targets), clicker: clicker, conditions: FakeDragConditions(),
            windows: FakeMenuWindows(), displays: { [BarFixture.main] }, accessibilityGranted: { true },
            menuBarOwner: { 42 }, now: { time.now() }, sleep: { try await time.sleep($0) },
            repairControls: {
                repairRanBeforeLease = leases.begun.isEmpty
                leases.canArrange = true
                leases.isOutOfOrder = false
                return true
            })
        #expect(delegator.refusal() == nil)
        let result = await delegator.click(BarFixture.member("h1"), button: .left)
        #expect(repairRanBeforeLease)
        #expect(result == .clicked(.noMenu))
        #expect(leases.begun == [.hidden])
        #expect(clicker.clicks.count == 1)
    }

    @Test(
        "R5.b: ClickDelegator refuses without repair when not outOfOrder or recording, and fails .zonesProblem if repair fails",
        .tags(.negative))
    func refusesOrFailsWhenNotOutOfOrderOrRepairFails() async {
        let time = FakeTime()
        let notOut = FakeLeases()
        notOut.canArrange = false
        notOut.isOutOfOrder = false
        var repairs = 0
        let blocked = ClickDelegator(
            zones: notOut, scanner: FakeClickScanner([], menusEnd: 700),
            apps: FakeRunningApps(BarFixture.targets), clicker: FakeClicker(), conditions: FakeDragConditions(),
            windows: FakeMenuWindows(), displays: { [BarFixture.main] }, accessibilityGranted: { true },
            menuBarOwner: { 42 }, now: { time.now() }, sleep: { try await time.sleep($0) },
            repairControls: {
                repairs += 1
                return true
            })
        #expect(blocked.refusal() == .zonesProblem)
        #expect(await blocked.click(BarFixture.member("h1"), button: .left) == .refused(.zonesProblem))
        #expect(repairs == 0)
        #expect(notOut.begun.isEmpty)

        let broken = FakeLeases()
        broken.canArrange = false
        broken.isOutOfOrder = true
        let failRepair = ClickDelegator(
            zones: broken, scanner: FakeClickScanner([], menusEnd: 700),
            apps: FakeRunningApps(BarFixture.targets), clicker: FakeClicker(), conditions: FakeDragConditions(),
            windows: FakeMenuWindows(), displays: { [BarFixture.main] }, accessibilityGranted: { true },
            menuBarOwner: { 42 }, now: { time.now() }, sleep: { try await time.sleep($0) },
            repairControls: { false })
        #expect(failRepair.refusal() == nil)
        #expect(await failRepair.click(BarFixture.member("h1"), button: .left) == .failed(.zonesProblem))
        #expect(broken.begun.isEmpty)

        let recording = ClickDelegator(
            zones: broken, scanner: FakeClickScanner([], menusEnd: 700),
            apps: FakeRunningApps(BarFixture.targets), clicker: FakeClicker(), conditions: FakeDragConditions(),
            windows: FakeMenuWindows(), displays: { [BarFixture.main] }, accessibilityGranted: { true },
            menuBarOwner: { 42 }, recordsClicks: true, now: { time.now() }, sleep: { try await time.sleep($0) },
            repairControls: {
                repairs += 1
                return true
            })
        #expect(recording.refusal() == .recording)
        #expect(await recording.click(BarFixture.member("h1"), button: .left) == .refused(.recording))
        #expect(repairs == 0)
    }

    /// Yields until `condition` holds, for up to `seconds` of real time.
    private func until(seconds: Double = 2, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }

    // MARK: - SPEC-FURL-2026-11-19-004: the display that holds the item

    /// The bar once Hidden shows on the built-in display B: h1 right of its notch, on B's bar at Quartz y 363 to 395.
    private static var onB: MenuBarScan {
        BarFixture.scan([
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.example.h1", frame: ScreenRect(x: 3500, y: 366, width: 24, height: 24)),
                appName: "H1")
        ])
    }

    private static var withoutH1: MenuBarScan {
        BarFixture.scan(BarFixture.leasedItems().filter { $0.reading.bundleIdentifier != "com.example.h1" })
    }

    @Test("R1: a member on the built-in display's bar, NookBar's icon there, is clicked at its centre")
    func clicksOnTheSecondDisplay() async {
        let rig = Rig(
            replies: [Self.onB], displays: [BarFixture.mainA, BarFixture.builtInB], iconDisplay: BarFixture.keyB)
        _ = await rig.delegator.click(BarFixture.member("h1"), button: .left)
        #expect(rig.clicker.clicks == [FakeClicker.Click(point: ScreenPoint(x: 3512, y: 378), button: .left)])
        #expect(rig.scanner.presses.isEmpty)
    }

    @Test(
        "R1.e: NookBar's icon on the LG while the reading puts the member on the built-in display: no click, no press",
        .tags(.negative))
    func iconOnAnotherDisplay() async {
        let rig = Rig(
            replies: [Self.onB], displays: [BarFixture.mainA, BarFixture.builtInB], iconDisplay: BarFixture.keyA)
        rig.scanner.pressOutcome = .pressed
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.noRoom))
        #expect(rig.clicker.clicks.isEmpty)
        #expect(rig.scanner.presses.isEmpty)
    }

    @Test(
        "R1.e2: with the icon's display unknown, a member on the built-in display gets nothing; one on the LG is clicked",
        .tags(.negative))
    func iconDisplayUnknown() async {
        let second = Rig(replies: [Self.onB], displays: [BarFixture.mainA, BarFixture.builtInB])
        second.scanner.pressOutcome = .pressed
        #expect(await second.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.noRoom))
        #expect(second.clicker.clicks.isEmpty)
        #expect(second.scanner.presses.isEmpty)
        let first = Rig(displays: [BarFixture.mainA, BarFixture.builtInB])
        _ = await first.delegator.click(BarFixture.member("h1"), button: .left)
        #expect(first.clicker.clicks.map(\.point) == [ScreenPoint(x: 1512, y: 15)])
    }

    @Test("R1.e3: with one display and the icon's display unknown, a member is clicked as before", .tags(.negative))
    func oneDisplayIconUnknown() async {
        let rig = Rig()
        _ = await rig.delegator.click(BarFixture.member("h1"), button: .left)
        #expect(rig.clicker.clicks.map(\.point) == [ScreenPoint(x: 1512, y: 15)])
    }

    @Test(
        "R2.a: a member the last reading lacks ends not shown, with no press, and names the other display when there is one"
    )
    func notShownWithoutAPress() async {
        let one = Rig(replies: [Self.withoutH1])
        one.scanner.pressOutcome = .pressed
        #expect(
            await one.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.notShown(otherDisplay: false))
        )
        #expect(one.scanner.presses.isEmpty)
        let two = Rig(
            replies: [Self.withoutH1], displays: [BarFixture.mainA, BarFixture.builtInB], iconDisplay: BarFixture.keyA)
        #expect(
            await two.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.notShown(otherDisplay: true)))
    }

    @Test(
        "R1.a, R1.b, R1.c of SPEC-FURL-2026-11-21-003: not shown says whether the display in use has a notch"
    )
    func notShownNamesTheNotch() async {
        let builtIn = Rig(
            replies: [Self.withoutH1], displays: [BarFixture.mainA, BarFixture.builtInB], iconDisplay: BarFixture.keyB)
        #expect(
            await builtIn.delegator.click(BarFixture.member("h1"), button: .left)
                == .failed(.notShown(otherDisplay: true, notch: true)))
        let lg = Rig(
            replies: [Self.withoutH1], displays: [BarFixture.mainA, BarFixture.builtInB], iconDisplay: BarFixture.keyA)
        #expect(
            await lg.delegator.click(BarFixture.member("h1"), button: .left)
                == .failed(.notShown(otherDisplay: true, notch: false)))
        let alone = Rig(replies: [Self.withoutH1], displays: [BarFixture.builtInB])
        #expect(
            await alone.delegator.click(BarFixture.member("h1"), button: .left)
                == .failed(.notShown(otherDisplay: false, notch: true)))
        // Q1 (review F2): with several displays and the icon's display unknown, no notch is named, even with the one
        // that has a notch listed first.
        let unknown = Rig(replies: [Self.withoutH1], displays: [BarFixture.builtInB, BarFixture.mainA])
        #expect(
            await unknown.delegator.click(BarFixture.member("h1"), button: .left)
                == .failed(.notShown(otherDisplay: true, notch: false)))
    }

    @Test("R2.e: every scan failing ends no room, as before", .tags(.negative))
    func everyScanFails() async {
        let rig = Rig(replies: [])
        rig.scanner.pressOutcome = .pressed
        #expect(await rig.delegator.click(BarFixture.member("h1"), button: .left) == .failed(.noRoom))
        #expect(rig.scanner.presses.isEmpty)
    }

    @Test("R3.a, R3.b: each reading's outcome is noted, with the display's place and x when the item was read")
    func readingNotes() async {
        let rig = Rig(
            replies: [Self.onB], displays: [BarFixture.mainA, BarFixture.builtInB], iconDisplay: BarFixture.keyB)
        var notes: [DelegatedClick.ReadingNote] = []
        rig.delegator.onReading = { notes.append($0) }
        _ = await rig.delegator.click(BarFixture.member("h1"), button: .left)
        #expect(
            notes.first
                == DelegatedClick.ReadingNote(outcome: "placed", display: DisplayPosition(index: 2, count: 2), x: 3500))
        let missing = Rig(replies: [Self.withoutH1])
        var missingNotes: [DelegatedClick.ReadingNote] = []
        missing.delegator.onReading = { missingNotes.append($0) }
        _ = await missing.delegator.click(BarFixture.member("h1"), button: .left)
        #expect(missingNotes.first == DelegatedClick.ReadingNote(outcome: "not-in-reading"))
    }
}
