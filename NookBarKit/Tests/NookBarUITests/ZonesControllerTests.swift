import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// NookBar's zones on a fake menu bar that behaves as macOS 27.2 did on this Mac (R1 to R4, R6, R8, R9).
@Suite("Zones")
struct ZonesControllerTests {
    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private var hiddenShown: ZoneVisibility {
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        return visibility
    }

    /// The events a controller sends, kept by reference so that events after a test's setup reach it.
    final class EventLog {
        var all: [ZoneEvent] = []

        func contains(_ event: ZoneEvent) -> Bool {
            all.contains(event)
        }

        func contains(where match: (ZoneEvent) -> Bool) -> Bool {
            all.contains(where: match)
        }
    }

    /// A controller whose items are placed, after a clean launch whose scan has ended, so that it collapsed as saved.
    private func ready(
        bar: FakeMenuBar = FakeMenuBar(), store: FakeSettingsStore = FakeSettingsStore(.zones()),
        pointer: FakePointer = FakePointer(), windows: FakeMenuBarWindows = FakeMenuBarWindows(),
        time: FakeTime = FakeTime()
    ) async -> (ZonesController, FakeMenuBar, EventLog) {
        let (controller, _) = ZonesController.fake(
            bar: bar, store: store, windows: windows, pointer: pointer, time: time)
        let events = EventLog()
        controller.onEvent = { events.all.append($0) }
        await controller.start()
        controller.noteLaunchScanEnded()
        _ = await wait { controller.visibility == store.settings.menuBar.zonesAtQuit && !controller.isChanging }
        return (controller, bar, events)
    }

    @Test(
        "NookBar makes its items one after another, each once the one before is placed, the extensions left on at 0 pt")
    func placesOneByOne() async throws {
        let bar = FakeMenuBar()
        bar.placesLater = true
        let (controller, icon) = ZonesController.fake(bar: bar)
        var events: [ZoneEvent] = []
        controller.onEvent = { events.append($0) }
        await controller.start()
        #expect(
            bar.made == [
                .icon, .hiddenExtension, .hiddenFiller, .hiddenDivider, .alwaysHiddenExtension, .alwaysHiddenDivider,
            ])
        #expect(bar.madeAfterPlacement == [true, true, true, true, true, true])
        #expect(bar.items.map(\.control) == ControlItem.allCases)
        #expect(controller.isPlaced)
        #expect(controller.visibility == .allShown)
        #expect(bar.item(.hiddenExtension)?.isVisible == true)
        #expect(bar.item(.alwaysHiddenExtension)?.isVisible == true)
        #expect(bar.item(.hiddenExtension)?.length == 0)
        #expect(bar.item(.alwaysHiddenExtension)?.length == 0)
        #expect(bar.items.allSatisfy { $0.visibilitySets == 0 })
        #expect(bar.item(.hiddenDivider)?.length == 1)
        #expect(icon.isVisible)
        let placed = try #require(events.first)
        guard case .placed(let order, let xs) = placed else {
            Issue.record("the first event is \(placed)")
            return
        }
        #expect(order == ControlItem.allCases)
        #expect(xs == xs.sorted())
    }

    @Test("started from a task off the main actor, it still makes its items on the main thread")
    func startsOnTheMainThread() async {
        let bar = FakeMenuBar()
        let icon = bar.makeIcon()
        var threads: [Bool] = []
        let controller = ZonesController(
            icon: icon,
            makeItem: { control in
                threads.append(Thread.isMainThread)
                return bar.make(control)
            },
            store: FakeSettingsStore(.zones()), windows: FakeMenuBarWindows(), pointerInMenuBar: { false },
            reduceMotion: { true }, ticker: FakeTicker(), uncleanStart: false)
        await Task.detached {
            await controller.start()
        }.value
        #expect(threads == [true, true, true, true, true])
        #expect(controller.isPlaced)
        // As the composition root starts it: a task made on the main actor, with more to do after the start.
        let other = FakeMenuBar()
        let otherIcon = other.makeIcon()
        var later: [Bool] = []
        let second = ZonesController(
            icon: otherIcon,
            makeItem: { control in
                later.append(Thread.isMainThread)
                return other.make(control)
            },
            store: FakeSettingsStore(.zones()), windows: FakeMenuBarWindows(), pointerInMenuBar: { false },
            reduceMotion: { true }, ticker: FakeTicker(), uncleanStart: false,
            sleep: { try await Task.sleep(for: $0) })
        var after: [Bool] = []
        await Task {
            await second.start()
            after.append(onMainThread())
            second.noteLaunchScanEnded()
        }.value
        #expect(later == [true, true, true, true, true])
        #expect(after == [true])
    }

    @Test("with a real sleep between placements, the items are still made on the main thread")
    func realSleepStaysOnMainThread() async {
        let bar = FakeMenuBar()
        bar.placesLater = true
        func placeSoon() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
                MainActor.assumeIsolated { bar.placePending() }
            }
        }
        let icon = bar.makeIcon()
        placeSoon()
        var threads: [Bool] = []
        let controller = ZonesController(
            icon: icon,
            makeItem: { control in
                threads.append(Thread.isMainThread)
                let item = bar.make(control)
                placeSoon()
                return item
            },
            store: FakeSettingsStore(.zones()), windows: FakeMenuBarWindows(), pointerInMenuBar: { false },
            reduceMotion: { true }, ticker: FakeTicker(), uncleanStart: false,
            sleep: { try await Task.sleep(for: $0) })
        await controller.start()
        #expect(threads == [true, true, true, true, true])
        #expect(bar.madeAfterPlacement == [true, true, true, true, true, true])
        #expect(controller.isPlaced)
    }

    @Test("starting tells the icon that Hidden shows, so that a chevron starts turned")
    func startTurnsIcon() async {
        let (controller, _) = ZonesController.fake()
        var reported: [ZoneVisibility] = []
        controller.onVisibilityChange = { reported.append($0) }
        await controller.start()
        #expect(reported == [.allShown])
    }

    @Test("an item AppKit has not placed 1 s after it was made gives a notice, and the zones collapse back once it is")
    func notPlaced() async {
        let bar = FakeMenuBar()
        bar.placesLater = true
        bar.holds = [.alwaysHiddenDivider]
        let (controller, _) = ZonesController.fake(bar: bar)
        await controller.start()
        #expect(controller.problem == .notPlaced)
        #expect(controller.notices.contains(.problem(.notPlaced)))
        controller.noteLaunchScanEnded()
        controller.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        bar.holds = []
        bar.placePending()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(controller.problem == nil)
    }

    @Test(
        "an icon not drawn while the main display's menu bar is off screen is not taken for no room", .tags(.negative))
    func iconHiddenWithMenuBar() async {
        let windows = FakeMenuBarWindows()
        let (controller, bar, _) = await ready(windows: windows)
        windows.mainMenuBarOnScreen = false
        bar.boundary = 2010
        bar.layout()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!controller.iconWithoutRoom)
        // Back on screen, the icon drawn and then pushed out again has no room.
        windows.mainMenuBarOnScreen = true
        bar.boundary = 396
        bar.layout()
        bar.boundary = 2010
        bar.layout()
        #expect(await wait(seconds: 3) { controller.iconWithoutRoom })
    }

    @Test(
        "an icon that stops being drawn just before a full-screen Space hides the menu bar is not taken for no room (finding 28)",
        .tags(.negative))
    func iconHiddenAsSpaceChanges() async {
        let windows = FakeMenuBarWindows()
        let (controller, bar, _) = await ready(windows: windows)
        // The icon's window stops being drawn while the Window Server still shows the main menu bar, which it takes off
        // screen before NookBar's second look, as a switch to a full-screen app's Space does.
        bar.boundary = 2010
        bar.layout()
        windows.mainMenuBarOnScreen = false
        try? await Task.sleep(for: .milliseconds(200))
        #expect(!controller.iconWithoutRoom)
        // With the menu bar still on screen at the second look, the icon has no room.
        windows.mainMenuBarOnScreen = true
        bar.boundary = 396
        bar.layout()
        bar.boundary = 2010
        bar.layout()
        #expect(await wait(seconds: 3) { controller.iconWithoutRoom })
    }

    @Test(
        "an icon not drawn while Mission Control is open, which leaves the menu bar on screen, is not taken for no room however long it stays open (T4 of SPEC-FURL-2026-11-13-002, R2.b)",
        .tags(.negative))
    func iconCoveredByMissionControl() async {
        let windows = FakeMenuBarWindows()
        let time = FakeTime()
        let (controller, bar, events) = await ready(windows: windows, time: time)
        let looksBefore = time.sleeps.count { $0 == ZonesController.iconRoomDelay }
        // Mission Control opens: the icon's window stops being drawn while the main menu bar stays on screen, as the
        // owner's swipe did on 2026-11-16, and stays so over six looks a second apart.
        windows.missionControlOpen = true
        bar.boundary = 2010
        bar.layout()
        #expect(
            await wait(seconds: 3) { time.sleeps.count { $0 == ZonesController.iconRoomDelay } >= looksBefore + 6 })
        #expect(!controller.iconWithoutRoom)
        #expect(!events.contains { if case .iconWithoutRoom(true, _, _) = $0 { true } else { false } })
        // Mission Control closes with the icon still not drawn: a later look finds no room after all (U1).
        windows.missionControlOpen = false
        #expect(await wait(seconds: 3) { controller.iconWithoutRoom })
    }

    @Test(
        "once Mission Control has closed, the icon's room is decided only at the look after the first that finds it closed (T4 of SPEC-FURL-2026-11-13-002, review F2)",
        .tags(.negative))
    func iconRoomTakesOneMoreLookAfterMissionControl() async {
        let windows = FakeMenuBarWindows()
        let time = FakeTime()
        let (controller, bar, _) = await ready(windows: windows, time: time)
        let looksBefore = time.sleeps.count { $0 == ZonesController.iconRoomDelay }
        // Three looks under Mission Control, then closed for good, the icon not drawn throughout: WindowManager's
        // windows go up to 0.5 s after Mission Control, and the icon may be drawn again only then (finding 35).
        windows.missionControlAnswers = [true, true, true]
        bar.boundary = 2010
        bar.layout()
        #expect(await wait(seconds: 3) { controller.iconWithoutRoom })
        // Looks 1 to 3 saw Mission Control, look 4 was the first to find it closed, look 5 decided.
        #expect(time.sleeps.count { $0 == ZonesController.iconRoomDelay } == looksBefore + 5)
    }

    @Test("a plain click shows Hidden and leaves Always hidden collapsed, with no permission needed")
    func clickShowsHidden() async {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(dividerLines: true)))
        #expect(controller.visibility == .collapsed)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == hiddenShown })
        #expect(bar.item(.hiddenDivider)?.length == 9)
        // The line comes once the check after the change finds the items in order (finding 31).
        #expect(await wait { bar.item(.hiddenDivider)?.line == .solid })
        #expect(bar.item(.hiddenExtension)?.isVisible == true)
        #expect(bar.item(.hiddenExtension)?.length == 0)
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1080)
        #expect(bar.item(.alwaysHiddenExtension)?.isVisible == true)
    }

    @Test("Option-click shows Always hidden too, from collapsed both zones, and a plain click collapses both")
    func optionClick() async {
        let (controller, _, _) = await ready()
        controller.click(.toggleAlwaysHidden)
        #expect(await wait { controller.visibility == .allShown })
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed })
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == hiddenShown })
        controller.click(.toggleAlwaysHidden)
        #expect(await wait { controller.visibility == .allShown })
    }

    @Test("the menu's click changes no zone", .tags(.negative))
    func menuClick() async {
        let (controller, bar, _) = await ready()
        let lengths = bar.items.map(\.length)
        controller.click(.openMenu)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .collapsed)
        #expect(bar.items.map(\.length) == lengths)
    }

    @Test("a collapsed zone's divider and extension are 1080 pt on a 2560 pt main display, and 637 pt on 1512 pt")
    func collapsedLengths() async {
        let (controller, bar, events) = await ready()
        #expect(bar.item(.hiddenDivider)?.length == 1080)
        #expect(bar.item(.hiddenExtension)?.length == 1080)
        #expect(bar.item(.hiddenExtension)?.isVisible == true)
        #expect(controller.collapsedPair.dividerLength == 1080)
        #expect(await wait { events.contains(.collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 1080)) })
        let narrow = FakeMenuBar()
        narrow.screenWidth = 1512
        narrow.rightEdge = 1400
        narrow.boundary = 849
        let (small, smallBar, _) = await ready(bar: narrow)
        #expect(small.collapsedPair.dividerLength == 637)
        #expect(smallBar.item(.hiddenExtension)?.length == 637)
    }

    @Test("an extension macOS put left of its divider still hides, the divider then against the icon")
    func extensionOnTheLeft() async throws {
        let (controller, bar, events) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        bar.move(hiddenExtension, to: 2)
        controller.click(.toggleHidden)
        #expect(await wait { events.contains(.collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 1080)) })
        #expect(controller.problem == nil)
        #expect(bar.item(.hiddenDivider)?.length == 1080)
    }

    @Test("NookBar never turns an item off or on: collapsing and showing again only change lengths")
    func neverTurnsItemsOff() async {
        let bar = FakeMenuBar()
        let (controller, _, _) = await ready(bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(controller.problem == nil)
        #expect(bar.item(.hiddenExtension)?.length == 1080)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        #expect(bar.item(.hiddenExtension)?.length == 0)
        #expect(bar.items.allSatisfy { $0.visibilitySets == 0 })
    }

    @Test("an extension the user turned off shows every zone, says so, and stays off", .tags(.negative))
    func extensionTurnedOff() async throws {
        let (controller, bar, _) = await ready()
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        hiddenExtension.visibleValue = false
        bar.layout()
        hiddenExtension.onChange?()
        #expect(await wait { controller.problem == .missing(.hiddenExtension) })
        #expect(await wait { controller.visibility == .allShown && !controller.isChanging })
        #expect(hiddenExtension.visibilitySets == 0)
        controller.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
    }

    @Test(
        "an extension that comes back away from its divider stops the collapse before anything grows", .tags(.negative))
    func extensionAway() async throws {
        let (controller, bar, events) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        bar.move(hiddenExtension, to: 0)
        controller.click(.toggleHidden)
        #expect(await wait { controller.problem == .outOfOrder })
        // The log says where AppKit showed each item, the extension that came back among them.
        let seen = events.all.compactMap { event -> [ControlItem: ControlFrame]? in
            if case .seen(let frames) = event { frames } else { nil }
        }
        #expect(seen.count == 1)
        #expect(seen.first?.count == 6)
        #expect(seen.first?[.hiddenExtension]?.visible == true)
        #expect(controller.visibility == .allShown)
        #expect(bar.item(.hiddenDivider)?.lengths.contains(1080) == false)
        #expect(bar.item(.hiddenExtension)?.length == 0)
    }

    @Test("an extension macOS drops lowers the length 10 %, and after five lowerings every zone shows")
    func droppedLengths() async {
        let bar = FakeMenuBar()
        bar.cap = 1000
        let (controller, _, events) = await ready(bar: bar)
        #expect(await wait { controller.collapsedPair.dividerLength == 972 })
        #expect(events.contains { if case .dropped(_, next: 972) = $0 { true } else { false } })
        #expect(await wait { bar.item(.hiddenExtension)?.length == 972 })
        #expect(bar.item(.hiddenExtension)?.length == 972)
        #expect(controller.problem == nil)
        let tight = FakeMenuBar()
        tight.cap = 300
        let (stuck, stuckBar, stuckEvents) = await ready(bar: tight)
        #expect(await wait { stuck.problem == .lengthsExhausted })
        #expect(stuck.visibility == .allShown)
        #expect(stuckEvents.contains { if case .dropped(_, next: nil) = $0 { true } else { false } })
        #expect(await wait { stuckBar.item(.hiddenDivider)?.length == 1 })
        stuck.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(stuck.visibility == .allShown)
    }

    @Test("Hidden collapsed with its divider still drawn says its items may show")
    func hiddenMayShow() async {
        let bar = FakeMenuBar()
        bar.screenWidth = 3008
        bar.rightEdge = 2900
        bar.boundary = 300
        let (controller, _, _) = await ready(bar: bar)
        #expect(await wait { controller.hiddenMayShow })
        controller.click(.toggleHidden)
        #expect(await wait { !controller.hiddenMayShow })
    }

    @Test("after an unclean session every zone stays shown, the layout is marked unsettled, and nothing collapses")
    func uncleanStart() async {
        let store = FakeSettingsStore(.zones())
        let bar = FakeMenuBar()
        let (controller, _) = ZonesController.fake(bar: bar, store: store, uncleanStart: true)
        var events: [ZoneEvent] = []
        controller.onEvent = { events.append($0) }
        await controller.start()
        controller.noteLaunchScanEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        #expect(controller.uncleanStart)
        #expect(store.settings.layoutUnsettled)
        #expect(events.contains(.keptShownAfterUncleanSession))
        #expect(bar.item(.hiddenDivider)?.length == 1)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed })
        #expect(!controller.uncleanStart)
        #expect(store.settings.layoutUnsettled)
    }

    @Test("a clean launch collapses as saved only once the launch scan has ended", .tags(.negative))
    func restoreWaitsForTheScan() async {
        let store = FakeSettingsStore(.zones())
        let (controller, _) = ZonesController.fake(store: store)
        var events: [ZoneEvent] = []
        controller.onEvent = { events.append($0) }
        await controller.start()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed })
        #expect(events.contains(.restored(.collapsed)))
        let (kept, _, keptEvents) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        #expect(kept.visibility == .allShown)
        #expect(keptEvents.contains(.restored(.allShown)))
    }

    @Test(
        "the always-hidden divider right of the hidden one stops hiding, even on a click, until it is back",
        .tags(.negative))
    func outOfOrder() async throws {
        let (controller, bar, events) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        let alwaysHidden = try #require(bar.item(.alwaysHiddenDivider))
        bar.move(alwaysHidden, to: 3)
        controller.click(.toggleHidden)
        #expect(await wait { controller.problem == .outOfOrder })
        #expect(controller.visibility == .allShown)
        #expect(bar.item(.hiddenDivider)?.length == 1)
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1)
        // The click stays the user's choice: once the divider is back, the zones collapse with no second click (R5.b of
        // SPEC-FURL-2026-11-19-005).
        let before = events.all.count
        bar.move(alwaysHidden, to: 0)
        #expect(await wait { controller.visibility == .collapsed })
        #expect(controller.problem == nil)
        let causes = events.all.dropFirst(before).compactMap { event -> ZonesController.Cause? in
            if case .changed(_, let cause, _, _, _, _) = event { cause } else { nil }
        }
        #expect(causes == [.recovered])
    }

    @Test("the icon turned off shows every zone; a ⌘-drag that leaves the order right changes nothing")
    func iconTurnedOff() async throws {
        let (controller, bar, _) = await ready()
        let icon = try #require(bar.item(.icon))
        icon.isVisible = false
        #expect(await wait { controller.problem == .missing(.icon) })
        #expect(controller.visibility == .allShown)
    }

    @Test(
        "an icon hidden at 0 pt keeps a drawn 16 pt window: no problem, no 'no room', and a collapse still checks (R11, D7)",
        .tags(.negative))
    func hiddenIconHasRoom() async throws {
        let (controller, bar, _) = await ready()
        let icon = try #require(bar.item(.icon))
        // As StatusItemController.setHidden(true) leaves it (slice 7, R11): length 0, the window 16 pt (finding 25).
        icon.length = 0
        bar.layout()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.problem == nil)
        #expect(!controller.iconWithoutRoom)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility.isShown(.hidden) && !controller.isChanging })
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(controller.problem == nil)
        #expect(!controller.iconWithoutRoom)
    }

    @Test("the icon macOS has no room for keeps the zones as they are and says so", .tags(.negative))
    func iconWithoutRoom() async throws {
        let (controller, bar, events) = await ready()
        bar.boundary = 2010
        bar.layout()
        #expect(await wait(seconds: 3) { controller.iconWithoutRoom })
        #expect(controller.visibility == .collapsed)
        #expect(controller.problem == nil)
        // R4 of SPEC-FURL-2026-11-13-004: the line names where the icon's window is and its display's width.
        let x = try #require(bar.item(.icon)).controlFrame.frame.minX
        #expect(events.all.contains(.iconWithoutRoom(true, x: x, displayWidth: 2560)))
    }

    @Test("quitting keeps the zones the user chose, not the ones NookBar forced shown")
    func savesTheChoice() async throws {
        let store = FakeSettingsStore(.zones())
        let (controller, bar, _) = await ready(store: store)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == hiddenShown })
        controller.saveState()
        #expect(store.settings.menuBar.zonesAtQuit == hiddenShown)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed })
        let icon = try #require(bar.item(.icon))
        icon.isVisible = false
        #expect(await wait { controller.visibility == .allShown })
        controller.saveState()
        #expect(store.settings.menuBar.zonesAtQuit == .collapsed)
    }

    @Test("Always hidden draws its dashed line only once a reading with every zone shown found items in it")
    func dashedLine() async {
        let (controller, bar, _) = await ready(
            store: FakeSettingsStore(.zones(zonesAtQuit: .allShown, dividerLines: true)))
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1)
        #expect(bar.item(.alwaysHiddenDivider)?.line == nil)
        controller.noteReading(ZoneReadings.withAlwaysHiddenItem)
        #expect(await wait { bar.item(.alwaysHiddenDivider)?.line == .dashed })
        #expect(bar.item(.alwaysHiddenDivider)?.length == 9)
    }

    @Test("a zone the user opened collapses after 5 s with the pointer off the bar, then nothing waits")
    func autoCollapse() async {
        let time = FakeTime()
        let (controller, _, events) = await ready(store: FakeSettingsStore(.zones(autoCollapse: true)), time: time)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && time.sleeps.contains(.seconds(5)) })
        #expect(
            await wait {
                events.contains(
                    .changed(.collapsed, cause: .autoCollapse, lengths: .even(1080, width: 2560), width: 2560))
            })
    }

    @Test("collapsing Always hidden while the Hidden the user opened still shows keeps the auto-collapse going")
    func partialCollapseStillAutoCollapses() async {
        let time = FakeTime()
        let (controller, _, _) = await ready(store: FakeSettingsStore(.zones(autoCollapse: true)), time: time)
        controller.click(.toggleAlwaysHidden)
        #expect(await wait { controller.visibility == .allShown })
        controller.click(.toggleAlwaysHidden)
        #expect(await wait { controller.visibility == hiddenShown })
        #expect(await wait { controller.visibility == .collapsed })
    }

    @Test("with the pointer in the bar, or a menu open, it asks again every 2 s", .tags(.negative))
    func autoCollapseWaits() async {
        let time = FakeTime()
        let pointer = FakePointer()
        pointer.inMenuBar = true
        let (controller, _, _) = await ready(
            store: FakeSettingsStore(.zones(autoCollapse: true)), pointer: pointer, time: time)
        controller.click(.toggleHidden)
        #expect(await wait { time.sleeps.filter { $0 == .seconds(2) }.count >= 2 })
        #expect(controller.visibility == hiddenShown)
        pointer.inMenuBar = false
        #expect(await wait { controller.visibility == .collapsed })
    }

    @Test("zones shown at launch or by Settings' toggle off collapse on their own never", .tags(.negative))
    func noAutoCollapseAtLaunch() async {
        let time = FakeTime()
        let (controller, _, _) = await ready(
            store: FakeSettingsStore(.zones(zonesAtQuit: .allShown, autoCollapse: true)), time: time)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        #expect(!time.sleeps.contains(.seconds(5)))
        let (manual, _, _) = await ready(store: FakeSettingsStore(.zones(autoCollapse: false)), time: time)
        manual.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(manual.visibility == hiddenShown)
    }

    @Test("Show Hidden Items opens Hidden as a click does, and Hide Items collapses every zone")
    func settingsButtons() async {
        let (controller, _, _) = await ready()
        controller.showHiddenItems()
        #expect(await wait { controller.visibility == hiddenShown })
        controller.hideItems()
        #expect(await wait { controller.visibility == .collapsed })
    }

    @Test("quitting takes every divider and extension out of the menu bar")
    func removesAll() async {
        let (controller, bar, _) = await ready()
        controller.removeAll()
        #expect(bar.items.map(\.control) == [.icon])
    }

    // MARK: Arranging (slice 5, D9, R10)

    @Test("a run's hold shows every zone with cause arranging, and goes back to the zones chosen before it")
    func arrangingHold() async {
        let (controller, _, events) = await ready()
        #expect(controller.visibility == .collapsed)
        #expect(controller.canArrange)
        controller.beginArranging()
        #expect(controller.visibility == .allShown)
        #expect(await wait { controller.everyZoneShown })
        #expect(
            events.contains(where: {
                if case .changed(.allShown, cause: .arranging, _, _, _, _) = $0 { true } else { false }
            }
            ))
        controller.endArranging()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(controller.diagnostics.visibility == .collapsed)
    }

    @Test("a click while a run holds the zones waits for the run, then takes effect")
    func clickDuringHold() async {
        let (controller, _, _) = await ready()
        controller.beginArranging()
        #expect(await wait { controller.everyZoneShown })
        controller.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(controller.visibility == .allShown)
        controller.endArranging()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        controller.saveState()
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == hiddenShown })
    }

    @Test("the launch's restore waits for a run that holds the zones", .tags(.negative))
    func restoreWaitsForHold() async {
        let store = FakeSettingsStore(.zones())
        let (controller, _) = ZonesController.fake(store: store)
        await controller.start()
        controller.beginArranging()
        controller.noteLaunchScanEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        controller.endArranging()
        #expect(await wait { controller.visibility == .collapsed })
    }

    @Test("a problem, or items not placed yet, keep NookBar from arranging", .tags(.negative))
    func cannotArrange() async {
        let (controller, _) = ZonesController.fake()
        #expect(!controller.canArrange)
        let (outOfOrder, bar, _) = await ready()
        bar.move(bar.item(.alwaysHiddenDivider)!, to: 5)
        #expect(await wait { outOfOrder.problem == .outOfOrder })
        #expect(!outOfOrder.canArrange)
    }

    @Test("NookBar's items' spans are their windows' frames as AppKit reports them, length plus 16 pt")
    func ownSpans() async {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        let spans = controller.ownSpans
        #expect(spans.count == 6)
        for control in ControlItem.allCases {
            let frame = bar.item(control)!.frame
            #expect(spans[control] == frame.minX...frame.maxX)
        }
        #expect(spans[.hiddenExtension].map { $0.upperBound - $0.lowerBound } == 16)
    }

    @Test("every zone shown at the user's request is told once it has settled (R10.a)")
    func everyZoneShownTold() async {
        let (controller, _, _) = await ready()
        var told = 0
        controller.onEveryZoneShown = { told += 1 }
        controller.click(.toggleAlwaysHidden)
        #expect(await wait { told == 1 })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 1)
    }

    @Test("every zone shown for a run, at launch, or with Hidden alone, is not told (R10.b)", .tags(.negative))
    func everyZoneShownNotTold() async {
        let (controller, _, _) = await ready()
        var told = 0
        controller.onEveryZoneShown = { told += 1 }
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        controller.beginArranging()
        #expect(await wait { controller.everyZoneShown })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 0)
        controller.endArranging()
    }

    @Test("items out of order at the launch's restore keep every zone shown and are told once (R1.a of 11-19-001)")
    func outOfOrderAtRestoreTold() async throws {
        let bar = FakeMenuBar()
        let (controller, _) = ZonesController.fake(bar: bar, store: FakeSettingsStore(.zones()))
        var told = 0
        controller.onEveryZoneShown = { told += 1 }
        await controller.start()
        bar.move(try #require(bar.item(.alwaysHiddenDivider)), to: 3)
        controller.noteLaunchScanEnded()
        #expect(await wait { told == 1 })
        #expect(controller.problem == .outOfOrder)
        #expect(controller.visibility == .allShown)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 1)
    }

    @Test("an item out of order while the zones are collapsed is told once the safety show has settled (R1.b)")
    func outOfOrderWhileCollapsedTold() async throws {
        let (controller, bar, _) = await ready()
        var told = 0
        var shownWhenTold: [Bool] = []
        controller.onEveryZoneShown = {
            told += 1
            shownWhenTold.append(controller.everyZoneShown)
        }
        bar.move(try #require(bar.item(.alwaysHiddenDivider)), to: 5)
        #expect(await wait { told == 1 })
        #expect(shownWhenTold == [true])
        #expect(controller.problem == .outOfOrder)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 1)
    }

    @Test("collapses refused while the items stay out of order are not told again (R1.c)", .tags(.negative))
    func outOfOrderToldOncePerEpisode() async throws {
        let (controller, bar, _) = await ready()
        var told = 0
        controller.onEveryZoneShown = { told += 1 }
        bar.move(try #require(bar.item(.alwaysHiddenDivider)), to: 5)
        #expect(await wait { told == 1 })
        controller.click(.toggleHidden)
        controller.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 1)
        #expect(controller.visibility == .allShown)
    }

    @Test("NookBar's items out of order while a mouse button is held are judged once it is released (R3.a)")
    func outOfOrderWaitsForTheButton() async throws {
        let pointer = FakePointer()
        let (controller, bar, _) = await ready(pointer: pointer)
        var readsWhenFlagged: [Int] = []
        let log = controller.onEvent
        controller.onEvent = { event in
            log?(event)
            if event == .problem(.outOfOrder) {
                readsWhenFlagged.append(pointer.buttonReads)
            }
        }
        pointer.heldFor = 5
        bar.move(try #require(bar.item(.alwaysHiddenDivider)), to: 5)
        #expect(controller.problem == nil)
        #expect(controller.visibility == .collapsed)
        #expect(await wait { controller.problem == .outOfOrder })
        #expect(await wait { controller.everyZoneShown })
        #expect(pointer.heldFor == 0)
        #expect(readsWhenFlagged.count == 1)
        #expect(readsWhenFlagged.allSatisfy { $0 > 5 })
    }

    @Test("an order broken and put right while a mouse button is held flags nothing (R3.b)", .tags(.negative))
    func outOfOrderPutRightWhileHeld() async throws {
        let pointer = FakePointer()
        let (controller, bar, events) = await ready(pointer: pointer)
        pointer.heldFor = 3
        let alwaysHidden = try #require(bar.item(.alwaysHiddenDivider))
        bar.move(alwaysHidden, to: 5)
        #expect(await wait { pointer.buttonReads >= 2 })
        bar.move(alwaysHidden, to: 0)
        #expect(await wait { pointer.heldFor == 0 && pointer.buttonReads >= 5 })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.problem == nil)
        #expect(!events.contains(.problem(.outOfOrder)))
        #expect(controller.visibility == .collapsed)
    }

    @Test("a button held for ever lets NookBar judge after 100 looks from the first, however its windows move (R3.c)")
    func outOfOrderWithAStuckButton() async throws {
        let pointer = FakePointer()
        let (controller, bar, _) = await ready(pointer: pointer)
        let iconX = try #require(bar.item(.icon)).frame.x
        var readsWhenFlagged: [Int] = []
        let log = controller.onEvent
        controller.onEvent = { event in
            log?(event)
            if event == .problem(.outOfOrder) {
                readsWhenFlagged.append(pointer.buttonReads)
            }
        }
        // One of NookBar's windows moves every 30 looks, as a meter's changing width moves them; each move started the
        // 100 looks again before (review W1).
        pointer.onRead = { reads in
            guard reads % 30 == 0, reads <= 240 else { return }
            Task { @MainActor in bar.slide(.icon, toX: iconX) }
        }
        pointer.buttonDown = true
        bar.move(try #require(bar.item(.alwaysHiddenDivider)), to: 5)
        #expect(await wait { controller.problem == .outOfOrder })
        #expect(await wait { controller.everyZoneShown })
        #expect(readsWhenFlagged.count == 1)
        #expect(readsWhenFlagged.allSatisfy { $0 > ZonesController.buttonWaitLooks })
        #expect(readsWhenFlagged.allSatisfy { $0 <= ZonesController.buttonWaitLooks + 15 })
    }

    @Test(
        "a lease that ends while the button is held over items out of order waits for the release (R3.d)",
        .tags(.negative))
    func leaseEndWaitsForTheButton() async throws {
        let pointer = FakePointer()
        let (controller, bar, events) = await ready(pointer: pointer)
        let lease = controller.beginLease(.alwaysHidden)
        #expect(await wait { controller.everyZoneShown })
        pointer.heldFor = 50
        let alwaysHidden = try #require(bar.item(.alwaysHiddenDivider))
        bar.move(alwaysHidden, to: 5)
        controller.endLease(lease)
        #expect(!events.contains(.problem(.outOfOrder)))
        #expect(controller.visibility == .allShown)
        bar.move(alwaysHidden, to: 0)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(!events.contains(.problem(.outOfOrder)))
        #expect(pointer.heldFor == 0)
    }

    @Test("a change that settles while the button is held over items out of order is judged after the release (R3.d)")
    func settledChangeWaitsForTheButton() async throws {
        let pointer = FakePointer()
        let (controller, bar, _) = await ready(pointer: pointer)
        var readsWhenFlagged: [Int] = []
        let log = controller.onEvent
        controller.onEvent = { event in
            log?(event)
            if event == .problem(.outOfOrder) {
                readsWhenFlagged.append(pointer.buttonReads)
            }
        }
        pointer.heldFor = 20
        bar.move(try #require(bar.item(.alwaysHiddenDivider)), to: 5)
        controller.click(.toggleHidden)
        #expect(await wait { controller.problem == .outOfOrder })
        #expect(readsWhenFlagged.count == 1)
        #expect(readsWhenFlagged.allSatisfy { $0 > 20 })
    }

    @Test("a settled check put off by a held button draws the divider lines once it flags after the release (F23)")
    func deferredCheckDrawsLines() async throws {
        let pointer = FakePointer()
        let (controller, bar, _) = await ready(
            store: FakeSettingsStore(.zones(dividerLines: true)), pointer: pointer)
        let hiddenDivider = try #require(bar.item(.hiddenDivider))
        #expect(hiddenDivider.line == nil)
        pointer.heldFor = 20
        bar.move(try #require(bar.item(.alwaysHiddenDivider)), to: 5)
        controller.click(.toggleAlwaysHidden)
        #expect(await wait { controller.problem == .outOfOrder && controller.everyZoneShown })
        #expect(await wait { hiddenDivider.line == .solid })
    }

    @Test("R3.a of SPEC-FURL-2026-11-19-002: with the Arrow gap, a press on Hidden's arrow collapses every zone")
    func hiddenArrowCollapses() async throws {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        controller.dividerGap = .arrow
        var collapses = 0
        controller.onArrowCollapse = { collapses += 1 }
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        #expect(await wait { hiddenExtension.line == .arrow })
        hiddenExtension.press()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        // R4's trigger: the pointer reveal is told once (review F24).
        #expect(collapses == 1)
        // INV2: a collapsed extension has no arrow, so no press reaches it.
        #expect(hiddenExtension.line == nil)
        #expect(hiddenExtension.lengthValue > DividerLength.arrow)
        // INV1: no item of NookBar's is ever turned off or on.
        #expect(bar.items.allSatisfy { $0.visibilitySets == 0 })
    }

    @Test("R3.b of SPEC-FURL-2026-11-19-002: Always hidden's arrow collapses Always hidden only")
    func alwaysHiddenArrowCollapsesItsZone() async throws {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        controller.dividerGap = .arrow
        var collapses = 0
        controller.onArrowCollapse = { collapses += 1 }
        let alwaysHiddenExtension = try #require(bar.item(.alwaysHiddenExtension))
        #expect(await wait { alwaysHiddenExtension.line == .arrow })
        alwaysHiddenExtension.press()
        #expect(await wait { !controller.isChanging && !controller.visibility.isShown(.alwaysHidden) })
        #expect(controller.visibility.isShown(.hidden))
        #expect(bar.item(.hiddenExtension)?.line == .arrow)
        // Hidden still shows, so the pointer's gestures stay as they are (review W1).
        #expect(collapses == 0)
    }

    @Test(
        "R3.d of SPEC-FURL-2026-11-19-002: a press reaching a collapsed zone's extension runs no arrow action",
        .tags(.negative))
    func pressOnCollapsedExtension() async throws {
        let (controller, bar, _) = await ready()
        controller.dividerGap = .arrow
        var collapses = 0
        controller.onArrowCollapse = { collapses += 1 }
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        #expect(hiddenExtension.line == nil)
        hiddenExtension.onPress?()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .collapsed)
        // The guard on a shown zone keeps the pointer's gestures unspent (review F24).
        #expect(collapses == 0)
    }

    @Test("a gap picked while a change of the zones settles applies once it has (review W2)")
    func gapChangedDuringAChange() async throws {
        let (controller, bar, _) = await ready()
        controller.click(.toggleHidden)
        #expect(controller.isChanging)
        controller.dividerGap = .arrow
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        #expect(await wait { hiddenExtension.lengthValue == DividerLength.arrow && hiddenExtension.line == .arrow })
        controller.click(.toggleHidden)
        controller.click(.toggleHidden)
        controller.dividerGap = .blank
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        #expect(await wait { hiddenExtension.lengthValue == 0 && hiddenExtension.line == nil })
    }

    @Test("only an extension drawing its arrow arms its button (INV2, review W6)")
    func onlyAnExtensionsArrowArms() {
        #expect(StatusBarItem.armedZone(for: .arrow, on: .hiddenExtension) == .hidden)
        #expect(StatusBarItem.armedZone(for: .arrow, on: .alwaysHiddenExtension) == .alwaysHidden)
        #expect(StatusBarItem.armedZone(for: .arrow, on: .hiddenDivider) == nil)
        #expect(StatusBarItem.armedZone(for: .arrow, on: .alwaysHiddenDivider) == nil)
        #expect(StatusBarItem.armedZone(for: .arrow, on: .icon) == nil)
        #expect(StatusBarItem.armedZone(for: .arrow, on: nil) == nil)
        #expect(StatusBarItem.armedZone(for: .solid, on: .hiddenExtension) == nil)
        #expect(StatusBarItem.armedZone(for: .dashed, on: .alwaysHiddenExtension) == nil)
        #expect(StatusBarItem.armedZone(for: nil, on: .hiddenExtension) == nil)
    }

    // MARK: - SPEC-FURL-2026-11-24-002: what the press shields read

    @Test(
        "R3.a, R3.b of SPEC-FURL-2026-11-24-002: pressShieldFacts tell as a change begins, before a length is written, and once it has settled"
    )
    func pressShieldFactsFollowAChange() async throws {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        #expect(controller.pressShieldFacts.settled)
        #expect(controller.pressShieldFacts.lengths[.hiddenExtension] == 0)
        #expect(PressShield.rects(for: controller.pressShieldFacts, displays: [ZoneDisplays.mainA]).isEmpty)
        var tells: [(settled: Bool, length: Double)] = []
        controller.onPressShieldFactsChange = {
            tells.append((controller.pressShieldFacts.settled, hiddenExtension.lengthValue))
        }
        controller.click(.toggleHidden)
        #expect(tells.first?.settled == false)
        #expect(tells.first?.length == 0)
        #expect(await wait { !controller.visibility.isShown(.hidden) && !controller.isChanging })
        #expect(tells.last?.settled == true)
        let facts = controller.pressShieldFacts
        #expect(facts.settled)
        #expect(facts.lengths[.hiddenExtension] == 1080)
        #expect(facts.frames[.hiddenExtension]?.drawn == true)
        #expect(facts.frames[.hiddenDivider]?.drawn == false)
        #expect(facts.setAside.isEmpty)
        // The extension's shield, and left of it the idle filler's with the 4 pt reach: the same stretch as before
        // the filler, 16 pt longer (R7 of SPEC-FURL-2026-11-24-004).
        #expect(
            PressShield.rects(for: facts, displays: [ZoneDisplays.mainA]) == [
                .hiddenExtension: ScreenRect(x: 902, y: 1410, width: 1096, height: 30),
                .hiddenFiller: ScreenRect(x: 882, y: 1410, width: 20, height: 30),
            ])
    }

    @Test(
        "R3.d of SPEC-FURL-2026-11-24-002: a window that moves under a held mouse button tells the press shield at once"
    )
    func pressShieldHearsAMoveUnderAHeldButton() async throws {
        let pointer = FakePointer()
        let (controller, bar, _) = await ready(
            store: FakeSettingsStore(.zones(zonesAtQuit: .collapsed)), pointer: pointer)
        #expect(controller.pressShieldFacts.frames[.hiddenExtension]?.frame.minX == 902)
        var tells = 0
        controller.onPressShieldFactsChange = { tells += 1 }
        pointer.buttonDown = true
        bar.slide(.hiddenExtension, toX: 868)
        #expect(tells == 1)
        #expect(controller.pressShieldFacts.settled)
        #expect(controller.pressShieldFacts.frames[.hiddenExtension]?.frame.minX == 868)
        pointer.buttonDown = false
    }

    @Test(
        "the shared click target drops a mouse event NookBar posted, and passes a press with no mouse event behind it")
    func clickTargetDropsTaggedMouseOnly() throws {
        let target = StatusItemClickTarget()
        var clicks = 0
        target.onClick = { clicks += 1 }
        target.isTagged = { _ in true }
        let mouse = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 0))
        let key = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        target.handle(mouse)
        #expect(clicks == 0)
        target.handle(key)
        target.handle(nil)
        #expect(clicks == 2)
        target.isTagged = { _ in false }
        target.handle(mouse)
        #expect(clicks == 3)
    }

    @Test(
        "with the Blank gap, a press that reaches an extension collapses nothing and tells nothing (review F24)",
        .tags(.negative))
    func pressWithBlankDoesNothing() async throws {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        var collapses = 0
        controller.onArrowCollapse = { collapses += 1 }
        bar.item(.hiddenExtension)?.onPress?()
        bar.item(.alwaysHiddenExtension)?.onPress?()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        #expect(collapses == 0)
    }

    @Test(
        "an arrow press with no mouse event behind it, as VoiceOver's, counts whatever the last event held (review F25)"
    )
    func accessibilityPressCounts() {
        #expect(StatusBarItem.pressCounts(type: nil, modifiers: [.command]))
        #expect(StatusBarItem.pressCounts(type: .keyDown, modifiers: [.option, .control]))
        #expect(StatusBarItem.pressCounts(type: .leftMouseUp, modifiers: []))
        #expect(!StatusBarItem.pressCounts(type: .leftMouseUp, modifiers: [.command]))
        #expect(!StatusBarItem.pressCounts(type: .leftMouseDown, modifiers: [.option]))
    }

    @Test("R3.c of SPEC-FURL-2026-11-19-002: only a plain left press counts on an arrow", .tags(.negative))
    func arrowPressModifiers() {
        #expect(StatusBarItem.pressCounts(modifiers: []))
        #expect(StatusBarItem.pressCounts(modifiers: [.capsLock]))
        for modifiers: NSEvent.ModifierFlags in [.command, .option, .control, .shift, [.command, .option]] {
            #expect(!StatusBarItem.pressCounts(modifiers: modifiers))
        }
    }

    @Test("R5.a of SPEC-FURL-2026-11-19-002: picking Arrow while Hidden shows draws the arrow at once, zones unchanged")
    func arrowAppliesAtOnce() async throws {
        let (controller, bar, _) = await ready()
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        #expect(hiddenExtension.lengthValue == 0)
        #expect(hiddenExtension.line == nil)
        controller.dividerGap = .arrow
        #expect(hiddenExtension.lengthValue == DividerLength.arrow)
        #expect(hiddenExtension.line == .arrow)
        #expect(controller.visibility == hiddenShown)
        controller.dividerGap = .blank
        #expect(hiddenExtension.lengthValue == 0)
        #expect(hiddenExtension.line == nil)
    }

    @Test("an episode that starts while a run holds every zone asks for its reading once the run ends (R1.e)")
    func outOfOrderDuringARunToldAfter() async throws {
        let (controller, bar, _) = await ready()
        var told = 0
        controller.onEveryZoneShown = { told += 1 }
        controller.beginArranging()
        #expect(await wait { controller.everyZoneShown })
        bar.move(try #require(bar.item(.alwaysHiddenDivider)), to: 5)
        #expect(await wait { controller.problem == .outOfOrder })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 0)
        controller.endArranging()
        #expect(await wait { told == 1 })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 1)
    }

    @Test("an order put right and broken again is a new episode, told once more (R1.d)")
    func outOfOrderNewEpisodeTold() async throws {
        let (controller, bar, _) = await ready()
        var told = 0
        controller.onEveryZoneShown = { told += 1 }
        let alwaysHidden = try #require(bar.item(.alwaysHiddenDivider))
        bar.move(alwaysHidden, to: 5)
        #expect(await wait { told == 1 })
        bar.move(alwaysHidden, to: 0)
        #expect(await wait { controller.problem == nil })
        bar.move(alwaysHidden, to: 5)
        #expect(await wait { told == 2 })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 2)
    }
}

/// Whether the code runs on the main thread, which an async context may not ask `Thread` directly.
nonisolated func onMainThread() -> Bool {
    Thread.isMainThread
}

/// Readings for the dashed line: one with an item left of the always-hidden divider, every zone shown.
enum ZoneReadings {
    static let withAlwaysHiddenItem: MenuBarReading = {
        let nookBar = "com.lucasvu-labs.nookbar"
        func item(_ bundle: String, x: Double, identifier: String? = nil) -> ScannedItem {
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: bundle, identifier: identifier,
                    frame: ScreenRect(x: x, y: 3, width: 24, height: 24)),
                appName: bundle)
        }
        let scan = MenuBarScan(
            trusted: true,
            apps: [
                AppScan(
                    target: ScanTarget(processIdentifier: 1, bundleIdentifier: nookBar, name: "NookBar"), outcome: .read
                )
            ],
            items: [
                item("com.example.a", x: 100),
                item(nookBar, x: 200, identifier: ControlItem.alwaysHiddenDivider.identifier),
                item(nookBar, x: 300, identifier: ControlItem.hiddenDivider.identifier),
                item(nookBar, x: 400, identifier: ControlItem.icon.identifier),
            ])
        return MenuBarReading(scan: scan, readAt: .now, readDate: Date())
    }()

    static let withoutAlwaysHiddenItem: MenuBarReading = {
        let nookBar = "com.lucasvu-labs.nookbar"
        func item(_ bundle: String, x: Double, identifier: String? = nil) -> ScannedItem {
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: bundle, identifier: identifier,
                    frame: ScreenRect(x: x, y: 3, width: 24, height: 24)),
                appName: bundle)
        }
        let scan = MenuBarScan(
            trusted: true,
            apps: [
                AppScan(
                    target: ScanTarget(processIdentifier: 1, bundleIdentifier: nookBar, name: "NookBar"), outcome: .read
                )
            ],
            items: [
                item(nookBar, x: 200, identifier: ControlItem.alwaysHiddenDivider.identifier),
                item("com.example.h", x: 250),
                item(nookBar, x: 300, identifier: ControlItem.hiddenDivider.identifier),
                item(nookBar, x: 400, identifier: ControlItem.icon.identifier),
            ])
        return MenuBarReading(scan: scan, readAt: .now, readDate: Date())
    }()
}

extension ZonesControllerTests {
    // MARK: - Leases (slice 6, R3, R4, R9)

    @Test("a lease shows Hidden and leaves the zones the user chose; its end collapses Hidden again (R3)")
    func leaseShowsAndEnds() async {
        let store = FakeSettingsStore(.zones())
        let (controller, _, events) = await ready(store: store)
        #expect(!controller.isLeased)
        let lease = controller.beginLease(.hidden)
        #expect(controller.isLeased)
        #expect(controller.visibility.isShown(.hidden))
        #expect(!controller.visibility.isShown(.alwaysHidden))
        #expect(controller.holdsLease(lease))
        #expect(events.contains { if case .changed(_, .lease, _, _, _, _) = $0 { true } else { false } })
        #expect(await wait { controller.isSettled(showing: .hidden) })
        controller.saveState()
        #expect(store.settings.menuBar.zonesAtQuit == .collapsed)
        controller.endLease(lease)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(!controller.holdsLease(lease))
        #expect(!controller.isLeased)
    }

    @Test("a rule's hold shows Hidden without counting as a delegated click's lease, and ends with it (R6.h)")
    func ruleLease() async {
        let store = FakeSettingsStore(.zones())
        let (controller, _, _) = await ready(store: store)
        let hold = controller.beginRuleLease(.hidden)
        #expect(controller.visibility.isShown(.hidden))
        #expect(!controller.isLeased)
        #expect(controller.holdsLease(hold))
        controller.endLease(hold)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(!controller.holdsLease(hold))
    }

    @Test("the user's collapse ends a rule's hold too (R6.c)", .tags(.negative))
    func collapseEndsRuleLease() async {
        let (controller, _, _) = await ready()
        let hold = controller.beginRuleLease(.alwaysHidden)
        #expect(await wait { !controller.isChanging })
        controller.hideItems()
        #expect(!controller.holdsLease(hold))
    }

    @Test("a zone is not settled while it is collapsed or still changing", .tags(.negative))
    func notSettled() async {
        let (controller, _, _) = await ready()
        #expect(!controller.isSettled(showing: .hidden))
        _ = controller.beginLease(.hidden)
        #expect(!controller.isSettled(showing: .hidden))
    }

    @Test("a lease of Always hidden shows Hidden with it")
    func leaseAlwaysHidden() async {
        let (controller, _, _) = await ready()
        let lease = controller.beginLease(.alwaysHidden)
        #expect(controller.visibility == .allShown)
        controller.endLease(lease)
        #expect(await wait { controller.visibility == .collapsed })
    }

    @Test("the user's collapse ends every lease at once, and ending it later changes nothing (R4.d)", .tags(.negative))
    func userCollapseEndsLeases() async {
        let (controller, _, _) = await ready()
        let lease = controller.beginLease(.hidden)
        #expect(await wait { controller.isSettled(showing: .hidden) })
        controller.click(.toggleHidden)
        #expect(controller.visibility == .collapsed)
        #expect(!controller.holdsLease(lease))
        controller.endLease(lease)
        #expect(controller.visibility == .collapsed)
    }

    @Test("auto-collapse during a lease leaves the leased zone shown until the lease ends (R4.e)", .tags(.negative))
    func autoCollapseWaitsForTheLease() async {
        let store = FakeSettingsStore(.zones(autoCollapse: true))
        let (controller, _, _) = await ready(store: store)
        controller.click(.toggleHidden)
        let lease = controller.beginLease(.hidden)
        let collapsedChosen = await wait(seconds: 3) {
            controller.saveState()
            return store.settings.menuBar.zonesAtQuit == .collapsed
        }
        #expect(collapsedChosen)
        #expect(controller.visibility.isShown(.hidden))
        controller.endLease(lease)
        #expect(await wait(seconds: 3) { controller.visibility == .collapsed })
    }

    @Test("on a wide display where Hidden fits, auto-collapse collapses Always hidden only (R9.a)")
    func wideDisplayKeepsHidden() async {
        let store = FakeSettingsStore(.zones(zonesAtQuit: .collapsed, autoCollapse: true))
        let (controller, _, _) = await ready(store: store)
        controller.keepsHiddenOnAutoCollapse = { true }
        controller.click(.toggleAlwaysHidden)
        #expect(controller.visibility == .allShown)
        #expect(await wait(seconds: 3) { !controller.visibility.isShown(.alwaysHidden) })
        #expect(controller.visibility.isShown(.hidden))
        // Held, not chosen: the next launch restores the zones the user left collapsed (review F5).
        controller.saveState()
        #expect(store.settings.menuBar.zonesAtQuit == .collapsed)
        controller.click(.toggleHidden)
        #expect(controller.visibility == .collapsed)
    }

    @Test(
        "after an unclean start the end of a lease keeps every zone shown (HIDE-17, INV1, review F2)",
        .tags(.negative))
    func uncleanStartLease() async {
        let store = FakeSettingsStore(.zones())
        let (controller, _) = ZonesController.fake(store: store, uncleanStart: true)
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .allShown && !controller.isChanging })
        let lease = controller.beginLease(.hidden)
        controller.endLease(lease)
        #expect(controller.visibility == .allShown)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
    }

    @Test("without the wide-display check, auto-collapse collapses every zone as before (R9.b)", .tags(.negative))
    func autoCollapseAsBefore() async {
        let store = FakeSettingsStore(.zones(zonesAtQuit: .collapsed, autoCollapse: true))
        let (controller, _, _) = await ready(store: store)
        controller.keepsHiddenOnAutoCollapse = { false }
        controller.click(.toggleAlwaysHidden)
        #expect(await wait(seconds: 3) { controller.visibility == .collapsed })
    }

    @Test("zone toggles change lengths in one immediate step without starting the spring ticker (SPEC-2 R1)")
    func instantOpenAndClose() async {
        let bar = FakeMenuBar()
        let ticker = FakeTicker()
        let (controller, _) = ZonesController.fake(
            bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .collapsed, dividerLines: true)), ticker: ticker)
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        let framesBeforeOpen = controller.lengthFrames
        controller.click(.toggleHidden)
        #expect(controller.visibility == hiddenShown)
        #expect(controller.lengthFrames == framesBeforeOpen + 1)
        #expect(!ticker.isRunning)
        #expect(bar.item(.hiddenDivider)?.length == 9)
        #expect(bar.item(.hiddenExtension)?.length == 0)
        #expect(await wait { bar.item(.hiddenDivider)?.line == .solid && !controller.isChanging })

        let framesBeforeClose = controller.lengthFrames
        controller.click(.toggleHidden)
        #expect(controller.visibility == .collapsed)
        #expect(controller.lengthFrames == framesBeforeClose + 1)
        #expect(!ticker.isRunning)
        #expect(bar.item(.hiddenDivider)?.line == nil)
        #expect(bar.item(.hiddenDivider)?.length == 1080)
        #expect(bar.item(.hiddenExtension)?.length == 1080)
        #expect(await wait { !controller.isChanging })
    }

    @Test(
        "Always hidden confirmed empty by a full reading stays 1 pt and 0 pt even when collapsed, and updates if populated later or while changing (SPEC-2 R2)"
    )
    func alwaysHiddenEmptyAndTransition() async {
        let bar = FakeMenuBar()
        let (controller, _) = ZonesController.fake(
            bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .allShown, dividerLines: true)))
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .allShown && !controller.isChanging })

        controller.noteReading(ZoneReadings.withoutAlwaysHiddenItem)
        controller.click(.toggleHidden)
        #expect(controller.visibility == .collapsed)
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1)
        #expect(bar.item(.alwaysHiddenExtension)?.length == 0)
        #expect(bar.item(.hiddenDivider)?.length == 1080)
        #expect(bar.item(.hiddenExtension)?.length == 1080)
        #expect(await wait { !controller.isChanging })

        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1)
        #expect(bar.item(.alwaysHiddenExtension)?.length == 0)
        #expect(bar.item(.hiddenDivider)?.length == 9)

        // A full reading reporting an item in Always hidden while a transition is still settling refreshes lengths afterwards.
        controller.click(.toggleHidden)
        #expect(controller.isChanging)
        controller.noteReading(ZoneReadings.withAlwaysHiddenItem)
        #expect(await wait { !controller.isChanging && bar.item(.alwaysHiddenDivider)?.length == 1080 })
        #expect(bar.item(.alwaysHiddenExtension)?.length == 1080)

        controller.click(.toggleAlwaysHidden)
        #expect(await wait { bar.item(.alwaysHiddenDivider)?.line == .dashed && !controller.isChanging })
        #expect(bar.item(.alwaysHiddenDivider)?.length == 9)
    }

    @Test(
        "R3.a of SPEC-FURL-2026-11-21-001: an item the saved layout does not keep in Always hidden leaves it compact when collapsed"
    )
    func unsavedItemLeavesAlwaysHiddenCompact() async {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        controller.savedArrangement = { Arrangement(visible: [ItemKey(bundleIdentifier: "com.example.b")!]) }
        controller.noteReading(ZoneReadings.withAlwaysHiddenItem)
        #expect(controller.alwaysHiddenIsEmpty)
        // R3.i: the item it does not count still sits there, which the pointer's clicks must know.
        #expect(controller.alwaysHiddenHoldsItems)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1)
        #expect(bar.item(.alwaysHiddenExtension)?.length == 0)
    }

    @Test(
        "R3.b, R3.d of SPEC-FURL-2026-11-21-001: an item kept in Always hidden, or any item with no saved layout, keeps it long",
        .tags(.negative))
    func keptItemKeepsAlwaysHiddenLong() async {
        for saved in [Arrangement(alwaysHidden: [ItemKey(bundleIdentifier: "com.example.a")!]), nil] {
            let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
            controller.savedArrangement = { saved }
            controller.noteReading(ZoneReadings.withAlwaysHiddenItem)
            #expect(!controller.alwaysHiddenIsEmpty)
            controller.click(.toggleHidden)
            #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
            #expect(bar.item(.alwaysHiddenDivider)?.length == 1080)
        }
    }

    @Test(
        "R3.h of SPEC-FURL-2026-11-21-001: a saved layout that comes to keep the item in Always hidden after the reading counts it at once"
    )
    func savedLayoutChangeCountsAgain() async {
        final class Saved {
            var value: Arrangement?
        }
        let saved = Saved()
        saved.value = Arrangement(visible: [ItemKey(bundleIdentifier: "com.example.b")!])
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        controller.savedArrangement = { saved.value }
        controller.noteReading(ZoneReadings.withAlwaysHiddenItem)
        #expect(controller.alwaysHiddenIsEmpty)
        saved.value = Arrangement(alwaysHidden: [ItemKey(bundleIdentifier: "com.example.a")!])
        controller.savedArrangementChanged()
        #expect(!controller.alwaysHiddenIsEmpty)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1080)
    }

    @Test(
        "incomplete or off-screen menu bar readings do not overwrite Always hidden emptiness (SPEC-5 R1.a)",
        .tags(.negative))
    func incompleteOrHiddenBarIgnored() async {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        controller.noteReading(ZoneReadings.withoutAlwaysHiddenItem, mainMenuBarOnScreen: true)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1)

        // Incomplete reading reporting an item in Always hidden must be ignored.
        var incomplete = ZoneReadings.withAlwaysHiddenItem.scan
        incomplete.apps[0].outcome = .timedOut
        let incompleteReading = MenuBarReading(
            scan: incomplete, readAt: .now, readDate: Date(), zonesShown: true)
        controller.noteReading(incompleteReading, mainMenuBarOnScreen: true)
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1)

        // Complete reading while main display menu bar is hidden must also be ignored.
        controller.noteReading(ZoneReadings.withAlwaysHiddenItem, mainMenuBarOnScreen: false)
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1)
    }

    @Test("a user spacer left of always-hidden-divider collapses Always hidden and draws its dashed line (SPEC-5 R1.b)")
    func userSpacerInAlwaysHidden() async {
        let nookBar = "com.lucasvu-labs.nookbar"
        let scan = MenuBarScan(
            trusted: true,
            apps: [
                AppScan(
                    target: ScanTarget(processIdentifier: 1, bundleIdentifier: nookBar, name: "NookBar"), outcome: .read
                )
            ],
            items: [
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: nookBar, identifier: ItemIdentity.ownIdentifierPrefix + "spacer.1",
                        frame: ScreenRect(x: 100, y: 3.5, width: 24, height: 24)),
                    appName: "NookBar"),
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: nookBar, identifier: "\(nookBar).always-hidden-divider",
                        frame: ScreenRect(x: 200, y: 3.5, width: 24, height: 24)),
                    appName: "NookBar"),
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: nookBar, identifier: "\(nookBar).always-hidden-extension",
                        frame: ScreenRect(x: 224, y: 3.5, width: 24, height: 24)),
                    appName: "NookBar"),
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: nookBar, identifier: "\(nookBar).hidden-divider",
                        frame: ScreenRect(x: 300, y: 3.5, width: 24, height: 24)),
                    appName: "NookBar"),
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: nookBar, identifier: "\(nookBar).hidden-extension",
                        frame: ScreenRect(x: 324, y: 3.5, width: 24, height: 24)),
                    appName: "NookBar"),
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: nookBar, identifier: "\(nookBar).icon",
                        frame: ScreenRect(x: 350, y: 3.5, width: 24, height: 24)),
                    appName: "NookBar"),
            ])
        let reading = MenuBarReading(scan: scan, readAt: .now, readDate: Date(), zonesShown: true)
        let (controller, bar, _) = await ready(
            store: FakeSettingsStore(.zones(zonesAtQuit: .allShown, dividerLines: true)))
        controller.noteReading(reading, mainMenuBarOnScreen: true)
        #expect(await wait { bar.item(.alwaysHiddenDivider)?.line == .dashed && !controller.isChanging })
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1080)
        #expect(bar.item(.alwaysHiddenExtension)?.length == 1080)
    }

    @Test(
        "afterChange retries .placing up to 3 times and flags .notPlaced if still unplaced (SPEC-5 R1.c)",
        .tags(.negative))
    func placingRetriesAndFlagsNotPlaced() async throws {
        let bar = FakeMenuBar()
        let time = FakeTime()
        let (controller, _, events) = await ready(
            bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .collapsed)), time: time)
        let hiddenDivider = try #require(bar.item(.hiddenDivider))
        bar.holds.insert(.hiddenDivider)
        hiddenDivider.placed = false
        bar.layout()
        controller.click(.toggleHidden)
        // Stuck at x = 0 through settle + 3 x 50 ms retries -> flags .notPlaced and forces .allShown.
        #expect(
            await wait(seconds: 0.5) {
                events.contains(.problem(.notPlaced)) && controller.visibility == .allShown && !controller.isChanging
            })
    }

    @Test("afterChange resolves cleanly when .placing clears within 3 retries (SPEC-5 R1.c)")
    func placingRetryResolves() async throws {
        let bar = FakeMenuBar()
        let icon = bar.makeIcon()
        let store = FakeSettingsStore(.zones(zonesAtQuit: .collapsed, dividerLines: true))
        let time = FakeTime()
        var controller: ZonesController?
        var changingDuringRetry = false
        var settledDuringRetry = true
        let created = ZonesController(
            icon: icon, makeItem: { bar.make($0) }, store: store, windows: FakeMenuBarWindows(),
            pointerInMenuBar: { false }, reduceMotion: { true }, ticker: FakeTicker(),
            uncleanStart: false,
            sleep: { duration in
                try await time.sleep(duration)
                await MainActor.run {
                    if time.sleeps.count(where: { $0 == .milliseconds(50) }) == 1, let controller {
                        changingDuringRetry = controller.isChanging
                        settledDuringRetry = controller.isSettled(showing: .hidden)
                    }
                    if time.sleeps.count(where: { $0 == .milliseconds(50) }) == 2 {
                        _ = bar.holds.remove(.hiddenDivider)
                    }
                    bar.placePending()
                }
            })
        controller = created
        var events: [ZoneEvent] = []
        created.onEvent = { events.append($0) }
        await created.start()
        created.noteLaunchScanEnded()
        #expect(await wait { created.visibility == .collapsed && !created.isChanging })

        let hiddenDivider = try #require(bar.item(.hiddenDivider))
        bar.holds.insert(.hiddenDivider)
        hiddenDivider.placed = false
        bar.layout()
        created.click(.toggleHidden)
        #expect(await wait { hiddenDivider.line == .solid && !created.isChanging })
        #expect(changingDuringRetry)
        #expect(!settledDuringRetry)
        #expect(time.sleeps.count(where: { $0 == .milliseconds(50) }) == 2)
        #expect(!events.contains(.problem(.notPlaced)))
        #expect(created.visibility == hiddenShown)
    }

    @Test(
        "afterChange draws pending divider lines when .placing retries exhaust while already .allShown (review F1)",
        .tags(.negative))
    func placingExhaustedWhileAllShownDrawsLines() async throws {
        let bar = FakeMenuBar()
        let time = FakeTime()
        let (controller, _, events) = await ready(
            bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .collapsed, dividerLines: true)), time: time)
        #expect(controller.visibility == .collapsed)

        let hiddenDivider = try #require(bar.item(.hiddenDivider))
        #expect(hiddenDivider.line == nil)
        bar.holds.insert(.hiddenDivider)
        hiddenDivider.placed = false
        bar.layout()
        controller.showEveryZone()
        #expect(
            await wait(seconds: 0.5) {
                events.contains(.problem(.notPlaced)) && controller.visibility == .allShown && !controller.isChanging
            })
        #expect(hiddenDivider.line == .solid)
    }

    @Test(
        "arranging opens and closes via SpringCurve.dividers while interrupting with click snaps in 1 frame (SPEC-002 R3.a, U1)"
    )
    func arrangingAnimatesAndClickInterruptsInOneFrame() async {
        let bar = FakeMenuBar()
        let ticker = FakeTicker()
        let (controller, _) = ZonesController.fake(
            bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .collapsed)), ticker: ticker)
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })

        // beginArranging animates smoothly across multiple spring frames.
        let framesBeforeBegin = controller.lengthFrames
        controller.beginArranging()
        #expect(ticker.isRunning)
        var t = 10.0
        for _ in 0..<25 where ticker.isRunning {
            t += 1.0 / 60
            ticker.tick(t)
        }
        #expect(!ticker.isRunning)
        #expect(await wait { controller.everyZoneShown && !controller.isChanging })
        #expect(controller.lengthFrames > framesBeforeBegin + 1)

        // endArranging collapses smoothly across multiple frames, and an interrupting .click snaps in 1 frame.
        let framesBeforeEnd = controller.lengthFrames
        controller.endArranging()
        #expect(ticker.isRunning)
        t += 1.0 / 60
        ticker.tick(t)
        t += 1.0 / 60
        ticker.tick(t)
        #expect(controller.isChanging)
        #expect(controller.lengthFrames > framesBeforeEnd + 1)

        let framesBeforeClick = controller.lengthFrames
        controller.click(.toggleHidden)
        #expect(!ticker.isRunning)
        #expect(controller.visibility == hiddenShown)
        #expect(controller.lengthFrames == framesBeforeClick + 1)
        #expect(bar.item(.hiddenDivider)?.length == 1)
        t += 1.0 / 60
        ticker.tick(t)
        #expect(bar.item(.hiddenDivider)?.length == 1)
    }

    @Test("ZonesController exposes isOutOfOrder and clears stale problem when lookAgainAtOrder sees inOrder")
    func isOutOfOrderProperty() async throws {
        let (controller, bar, _) = await ready(store: FakeSettingsStore(.zones(zonesAtQuit: .allShown)))
        #expect(!controller.isOutOfOrder)
        let alwaysHidden = try #require(bar.item(.alwaysHiddenDivider))
        bar.move(alwaysHidden, to: 3)
        controller.click(.toggleHidden)
        #expect(await wait { controller.problem == .outOfOrder })
        #expect(controller.isOutOfOrder)
        bar.move(alwaysHidden, to: 0)
        #expect(await wait { controller.problem == nil && !controller.isOutOfOrder })
    }

    @Test("afterChange settling inOrder clears .outOfOrder even when windows aligned while isChanging")
    func afterChangeInOrderClearsOutOfOrder() async throws {
        // Real time, so that the safety change is still under way when the windows are back in order: a collapse no
        // longer flags at once, only the second look does (R5 of SPEC-FURL-2026-11-19-005).
        let rig = ZonesWhileBarMovesTests.Rig(zonesAtQuit: .allShown, settleTime: .milliseconds(300), realSleep: true)
        await rig.start()
        let controller = rig.controller
        controller.click(.toggleAlwaysHidden)
        #expect(await wait(seconds: 3) { !controller.isChanging && controller.visibility != .allShown })

        let alwaysHidden = try #require(rig.bar.item(.alwaysHiddenDivider))
        rig.bar.move(alwaysHidden, to: 3)
        #expect(await wait(seconds: 3) { controller.problem == .outOfOrder })
        #expect(controller.isChanging)

        rig.bar.move(alwaysHidden, to: 0)
        #expect(await wait(seconds: 3) { !controller.isChanging })
        #expect(controller.problem == nil)
        #expect(!controller.isOutOfOrder)
    }
}
