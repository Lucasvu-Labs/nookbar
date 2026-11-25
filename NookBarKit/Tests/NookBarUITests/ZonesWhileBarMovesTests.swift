import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// NookBar's zones while macOS still moves NookBar's windows: tens of milliseconds after their lengths change, and one
/// window after another, as slice 6's T10 showed on 2026-11-09 (finding 31, SPEC-FURL-2026-11-09-011). The changes
/// follow the spring frame by frame; `FakeMenuBar.slide(_:toX:)` puts a window where AppKit reported it on its way.
@Suite("Zones while the bar moves")
struct ZonesWhileBarMovesTests {
    private static var hiddenShown: ZoneVisibility {
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        return visibility
    }

    private static func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    /// A controller on a fake menu bar whose changes follow the spring one display frame per step.
    final class Rig {
        let bar: FakeMenuBar
        let ticker: FakeTicker
        let events: ZonesControllerTests.EventLog
        let controller: ZonesController
        let store: FakeSettingsStore
        private var clock = 100.0

        init(
            zonesAtQuit: ZoneVisibility, settleTime: Duration = .milliseconds(300), realSleep: Bool = false,
            displays: ZoneDisplays? = nil, showsHiddenWithRoom: Bool = false, autoCollapse: Bool = false,
            pointer: FakePointer = FakePointer(), collapseAfterLaunch: Bool = false,
            pause: (@Sendable (Duration) async -> Void)? = nil
        ) {
            let bar = FakeMenuBar()
            let ticker = FakeTicker()
            let events = ZonesControllerTests.EventLog()
            let time = FakeTime()
            let icon = bar.makeIcon()
            let store = FakeSettingsStore(
                .zones(zonesAtQuit: zonesAtQuit, autoCollapse: autoCollapse, showsHiddenWithRoom: showsHiddenWithRoom))
            let controller = ZonesController(
                icon: icon, makeItem: { bar.make($0) }, store: store,
                windows: FakeMenuBarWindows(), pointerInMenuBar: { pointer.inMenuBar },
                reduceMotion: { false }, ticker: ticker, uncleanStart: false,
                collapseAfterLaunch: collapseAfterLaunch, settleTime: settleTime,
                sleep: { duration in
                    // A test may hold a wait, as the settle of a change, until it chooses (review F6 of
                    // SPEC-FURL-2026-11-20-003).
                    if let pause {
                        await pause(duration)
                    }
                    if realSleep {
                        try await Task.sleep(for: duration)
                    } else {
                        try await time.sleep(duration)
                    }
                    await bar.placePending()
                }, displays: { displays?.connected ?? [] }, iconDisplay: { displays?.icon })
            controller.onEvent = { events.all.append($0) }
            self.bar = bar
            self.ticker = ticker
            self.events = events
            self.controller = controller
            self.store = store
        }

        /// Places the items and restores the zones as saved, the restore's spring run to its end and checked.
        func start() async {
            await controller.start()
            controller.noteLaunchScanEnded()
            finishSpring()
            _ = await settled()
        }

        /// Steps the running spring `count` display frames at 60 Hz.
        func step(_ count: Int) {
            for _ in 0..<count where ticker.isRunning {
                clock += 1.0 / 60
                ticker.tick(clock)
            }
        }

        func finishSpring() {
            step(100)
        }

        /// Whether the change was checked within 2 s.
        func settled() async -> Bool {
            await ZonesWhileBarMovesTests.wait { !controller.isChanging }
        }

        /// The events since `count` of them had been sent.
        func events(after count: Int) -> [ZoneEvent] {
            Array(events.all.dropFirst(count))
        }
    }

    private static func isCollapsed(_ event: ZoneEvent) -> Bool {
        if case .collapsed = event { true } else { false }
    }

    @Test(
        "a change that starts before the last one was checked drops that check: nothing is judged before settleTime (R1.a)",
        .tags(.negative))
    func newChangeDropsTheOldCheck() async {
        let rig = Rig(zonesAtQuit: .collapsed, settleTime: .milliseconds(120), realSleep: true)
        await rig.start()
        rig.controller.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(20))
        // Hidden is open and its check waits settleTime; the user collapses it again before that.
        let before = rig.events.all.count
        rig.controller.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!rig.events(after: before).contains(where: Self.isCollapsed))
        #expect(rig.controller.isChanging)
        #expect(!rig.ticker.isRunning)
        #expect(await rig.settled())
        #expect(
            rig.events(after: before).filter(Self.isCollapsed) == [
                .collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 1080)
            ])
    }

    @Test(
        "after a quick second click, the windows macOS still slides into place flag nothing (R1.b, 16:06:06.182)",
        .tags(.negative))
    func quickClicksFlagNothing() async throws {
        let rig = Rig(zonesAtQuit: .allShown)
        await rig.start()
        rig.controller.click(.toggleHidden)
        rig.finishSpring()
        // Every zone collapsed and its check waits 300 ms; the user opens Hidden before that.
        rig.controller.click(.toggleHidden)
        try? await Task.sleep(for: .milliseconds(50))
        rig.finishSpring()
        #expect(rig.controller.visibility == Self.hiddenShown)
        // AppKit's frames 20 to 50 ms after the spring's last step, as T10 logged them: the always-hidden extension, the
        // hidden divider and the hidden extension still 135, 22 and 68 pt short of their places.
        let alwaysHiddenExtension = try #require(rig.bar.item(.alwaysHiddenExtension)).frame.minX
        let hiddenDivider = try #require(rig.bar.item(.hiddenDivider)).frame.minX
        let hiddenExtension = try #require(rig.bar.item(.hiddenExtension)).frame.minX
        rig.bar.slide(.alwaysHiddenExtension, toX: alwaysHiddenExtension - 135)
        rig.bar.slide(.hiddenDivider, toX: hiddenDivider - 22)
        rig.bar.slide(.hiddenExtension, toX: hiddenExtension - 68)
        rig.bar.layout()
        #expect(!rig.events.contains(.problem(.outOfOrder)))
        #expect(await rig.settled())
        #expect(rig.controller.problem == nil)
        #expect(rig.controller.visibility == Self.hiddenShown)
    }

    @Test(
        "the icon's window moved before the Hidden pair's is no problem once the pair has moved too (R2.a, 16:06:18.339)",
        .tags(.negative))
    func iconMovesFirst() async throws {
        let rig = Rig(zonesAtQuit: Self.hiddenShown)
        await rig.start()
        let before = rig.events.all.count
        // An item right of the icon grows by 20 pt, and macOS moves the icon's window before the pair's: the icon reads
        // 4 pt left of the hidden extension.
        let icon = try #require(rig.bar.item(.icon)).frame.minX
        rig.bar.rightEdge -= 20
        rig.bar.slide(.icon, toX: icon - 20)
        rig.bar.layout()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.events(after: before).isEmpty)
        #expect(rig.controller.problem == nil)
        #expect(rig.controller.visibility == Self.hiddenShown)
        #expect(!rig.controller.isChanging)
    }

    @Test("a ⌘-drag that leaves the items out of order stops hiding once a second look finds the same (R2.b)")
    func realDisorderIsFlaggedAfterASecondLook() async throws {
        let rig = Rig(zonesAtQuit: .allShown)
        await rig.start()
        let alwaysHiddenDivider = try #require(rig.bar.item(.alwaysHiddenDivider))
        rig.bar.move(alwaysHiddenDivider, to: 3)
        #expect(rig.controller.problem == nil)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        #expect(rig.controller.visibility == .allShown)
        let seen = rig.events.all.filter { event in
            if case .seen = event { true } else { false }
        }
        #expect(seen.count == 1)
    }

    @Test(
        "a collapse asked on sliding windows during a change flags nothing and is made after that change's check (R3.a)",
        .tags(.negative))
    func collapseDuringAChange() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        rig.controller.click(.toggleHidden)
        // Hidden opens in one immediate step, both items of its pair drawn; macOS still moves windows during settleTime.
        #expect(rig.controller.isChanging)
        #expect(!rig.ticker.isRunning)
        #expect(try #require(rig.bar.item(.hiddenDivider)).drawn)
        let icon = try #require(rig.bar.item(.icon)).frame.minX
        let hiddenExtension = try #require(rig.bar.item(.hiddenExtension)).frame.minX
        rig.bar.slide(.icon, toX: icon + 10)
        rig.bar.slide(.hiddenExtension, toX: hiddenExtension + 10)
        let before = rig.events.all.count
        rig.controller.click(.toggleHidden)
        #expect(!rig.events.contains(.problem(.outOfOrder)))
        #expect(rig.controller.visibility == Self.hiddenShown)
        // The opening's check finds the items in order, and the collapse that waited for it is made with no new click.
        rig.finishSpring()
        #expect(await Self.wait { rig.controller.visibility == .collapsed })
        rig.finishSpring()
        #expect(await rig.settled())
        #expect(
            rig.events(after: before).filter(Self.isCollapsed) == [
                .collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 1080)
            ])
        #expect(rig.controller.problem == nil)
    }

    @Test(
        "a lease begun while a collapse click waits for a change keeps its zone shown until the lease ends (R3.d)",
        .tags(.negative))
    func leaseBegunWhileACollapseWaits() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        rig.controller.click(.toggleHidden)
        #expect(rig.controller.isChanging)
        #expect(!rig.ticker.isRunning)
        let icon = try #require(rig.bar.item(.icon)).frame.minX
        let hiddenExtension = try #require(rig.bar.item(.hiddenExtension)).frame.minX
        rig.bar.slide(.icon, toX: icon + 10)
        rig.bar.slide(.hiddenExtension, toX: hiddenExtension + 10)
        // The user's collapse waits for the opening's check; a click for an item of Hidden then holds Hidden shown.
        rig.controller.click(.toggleHidden)
        let lease = rig.controller.beginLease(.hidden)
        rig.finishSpring()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.controller.visibility == Self.hiddenShown)
        #expect(rig.controller.holdsLease(lease))
        #expect(await rig.settled())
        rig.controller.endLease(lease)
        #expect(await Self.wait { rig.controller.visibility == .collapsed })
        rig.finishSpring()
        #expect(await rig.settled())
        #expect(rig.controller.problem == nil)
    }

    @Test(
        "a lease that ends while its change is still checked flags nothing and collapses its zone after the check (R3.c)",
        .tags(.negative))
    func leaseEndsDuringItsChange() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        let lease = rig.controller.beginLease(.hidden)
        #expect(rig.controller.visibility == Self.hiddenShown)
        #expect(rig.controller.isChanging)
        // macOS still slides the icon and the hidden extension when the lease ends.
        let icon = try #require(rig.bar.item(.icon)).frame.minX
        let hiddenExtension = try #require(rig.bar.item(.hiddenExtension)).frame.minX
        rig.bar.slide(.icon, toX: icon + 10)
        rig.bar.slide(.hiddenExtension, toX: hiddenExtension + 10)
        rig.controller.endLease(lease)
        #expect(!rig.events.contains(.problem(.outOfOrder)))
        #expect(await Self.wait { rig.controller.visibility == .collapsed })
        rig.finishSpring()
        #expect(await rig.settled())
        #expect(rig.controller.problem == nil)
    }

    @Test(
        "a problem found before a change still refuses a collapse asked while that change runs (R3.b)",
        .tags(.negative))
    func knownProblemStillRefuses() async throws {
        let rig = Rig(zonesAtQuit: Self.hiddenShown, settleTime: .milliseconds(120), realSleep: true)
        await rig.start()
        let alwaysHiddenDivider = try #require(rig.bar.item(.alwaysHiddenDivider))
        rig.bar.move(alwaysHiddenDivider, to: 3)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        // Every zone now shows through the safety change, whose settle check still runs without starting the ticker.
        #expect(rig.controller.isChanging)
        #expect(!rig.ticker.isRunning)
        rig.controller.click(.toggleHidden)
        #expect(rig.controller.visibility == .allShown)
        #expect(rig.controller.problem == .outOfOrder)
        let seen = rig.events.all.filter { event in
            if case .seen = event { true } else { false }
        }
        #expect(seen.count == 1)
    }

    @Test("an opened zone's divider draws its line once the change is checked, not at the spring's last step (R4)")
    func lineWaitsForTheCheck() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        rig.controller.dividerLines = true
        let hiddenDivider = try #require(rig.bar.item(.hiddenDivider))
        #expect(hiddenDivider.line == nil)
        rig.controller.click(.toggleHidden)
        rig.finishSpring()
        #expect(hiddenDivider.length == 9)
        #expect(hiddenDivider.line == nil)
        #expect(await Self.wait { hiddenDivider.line == .solid })
        #expect(!rig.controller.isChanging)
        // The line comes off as soon as the zone starts to collapse (U3).
        rig.controller.click(.toggleHidden)
        #expect(hiddenDivider.line == nil)
    }

    @Test(
        "with NookBar's items really out of order, the Hidden divider shown for it still draws its line (R4.c)",
        .tags(.negative))
    func lineWithARealProblem() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        rig.controller.dividerLines = true
        // A ⌘-drag puts the icon left of the hidden extension while the zones are collapsed.
        let icon = try #require(rig.bar.item(.icon))
        rig.bar.move(icon, to: 3)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        // Every zone shows through the safety change, whose check still finds the items out of order.
        rig.finishSpring()
        #expect(await rig.settled())
        #expect(rig.controller.visibility == .allShown)
        #expect(rig.controller.problem == .outOfOrder)
        #expect(await Self.wait { rig.bar.item(.hiddenDivider)?.line == .solid })
    }

    // MARK: - R5, R6 of SPEC-FURL-2026-11-19-005: a second look before every zone shows for the order

    private static func causes(_ events: [ZoneEvent]) -> [ZonesController.Cause] {
        events.compactMap { event in
            if case .changed(_, let cause, _, _, _, _) = event { cause } else { nil }
        }
    }

    private static func isSeen(_ event: ZoneEvent) -> Bool {
        if case .seen = event { true } else { false }
    }

    /// The zones collapsed with Always hidden known to be empty, so that its pair is 1 and 0 pt, as on 2026-11-19.
    private static func collapsedWithAlwaysHiddenEmpty() async -> Rig {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        rig.controller.noteReading(ZoneReadings.withoutAlwaysHiddenItem)
        _ = await rig.settled()
        return rig
    }

    /// Hidden opened by a click, its change checked, and Always hidden empty, as at 13:39:40 on 2026-11-19.
    private static func hiddenOpenWithAlwaysHiddenEmpty() async -> Rig {
        let rig = await collapsedWithAlwaysHiddenEmpty()
        rig.controller.click(.toggleHidden)
        _ = await rig.settled()
        return rig
    }

    @Test(
        "a collapse asked on windows macOS still moves, with no change under way, waits for a second look (R5.a, 13:39:42)",
        .tags(.negative))
    func collapseOnMovingWindowsLooksAgain() async throws {
        let rig = await Self.hiddenOpenWithAlwaysHiddenEmpty()
        #expect(rig.controller.visibility == Self.hiddenShown)
        #expect(rig.controller.alwaysHiddenIsEmpty)
        // As AppKit read them at 13:39:42.777: the always-hidden pair 45 pt apart while macOS moves the windows.
        let divider = try #require(rig.bar.item(.alwaysHiddenDivider)).frame.minX
        rig.bar.slide(.alwaysHiddenDivider, toX: divider - 45)
        let before = rig.events.all.count
        rig.controller.click(.toggleHidden)
        #expect(!rig.events(after: before).contains(.problem(.outOfOrder)))
        #expect(await Self.wait { rig.controller.visibility == .collapsed })
        #expect(await rig.settled())
        #expect(rig.controller.problem == nil)
        #expect(Self.causes(rig.events(after: before)) == [.click])
    }

    @Test(
        "a collapse whose second look still finds the items out of order shows every zone, then collapses once they are right (R5.b, R6)",
        .tags(.negative))
    func collapseRefusedAfterTheLookComesBack() async throws {
        let rig = await Self.hiddenOpenWithAlwaysHiddenEmpty()
        let divider = try #require(rig.bar.item(.alwaysHiddenDivider))
        let before = rig.events.all.count
        // A ⌘-drag leaves the always-hidden divider right of the hidden pair: no second look finds it back in place.
        rig.bar.move(divider, to: 3)
        rig.controller.click(.toggleHidden)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        #expect(rig.controller.visibility == .allShown)
        let after = rig.events(after: before)
        #expect(after.filter(Self.isSeen).count == 1)
        let flagged = try #require(after.firstIndex(of: .problem(.outOfOrder)))
        #expect(flagged > 0)
        #expect(after[max(flagged - 1, 0)] == .judged(since: .itemMove, windowsWidth: 2560, appliedWidth: 2560))
        #expect(Self.causes(after) == [.safety])
        // The ⌘-drag is undone: the zones go to the collapse the user asked for.
        rig.bar.move(divider, to: 0)
        #expect(await Self.wait { rig.controller.visibility == .collapsed })
        #expect(rig.controller.problem == nil)
        #expect(Self.causes(rig.events(after: before)) == [.safety, .recovered])
    }

    @Test(
        "the check after a change that reads a window macOS still moves looks again rather than show every zone (R5.c)",
        .tags(.negative))
    func changeCheckLooksAgain() async throws {
        let rig = await Self.collapsedWithAlwaysHiddenEmpty()
        let before = rig.events.all.count
        // The opening's own check reads the always-hidden divider 45 pt off its place; the look after finds it in place.
        rig.bar.slideOnNextPlacement(.alwaysHiddenDivider, by: -45)
        rig.controller.click(.toggleHidden)
        #expect(await rig.settled())
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!rig.events(after: before).contains(.problem(.outOfOrder)))
        #expect(rig.controller.problem == nil)
        #expect(rig.controller.visibility == Self.hiddenShown)
        #expect(Self.causes(rig.events(after: before)) == [.click])
    }

    @Test(
        "a change's check whose second look finds the items still out of order logs it as the check after a change (R6)"
    )
    func changeCheckNamesItself() async throws {
        let rig = await Self.collapsedWithAlwaysHiddenEmpty()
        let divider = try #require(rig.bar.item(.alwaysHiddenDivider))
        let before = rig.events.all.count
        rig.controller.click(.toggleHidden)
        // A ⌘-drag during the opening's check: only that check and its second look read it.
        rig.bar.move(divider, to: 3)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        let after = rig.events(after: before)
        let flagged = try #require(after.firstIndex(of: .problem(.outOfOrder)))
        #expect(flagged > 0)
        #expect(after[max(flagged - 1, 0)] == .judged(since: .afterChange, windowsWidth: 2560, appliedWidth: 2560))
    }

    @Test("with an order problem standing, a collapse is refused at once, as before (R5.d)", .tags(.negative))
    func standingProblemRefusesAtOnce() async throws {
        let rig = await Self.hiddenOpenWithAlwaysHiddenEmpty()
        let divider = try #require(rig.bar.item(.alwaysHiddenDivider))
        rig.bar.move(divider, to: 3)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        #expect(await rig.settled())
        let before = rig.events.all.count
        rig.controller.click(.toggleHidden)
        #expect(rig.controller.visibility == .allShown)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.controller.visibility == .allShown)
        #expect(rig.controller.problem == .outOfOrder)
        #expect(Self.causes(rig.events(after: before)).isEmpty)
    }

    @Test(
        "a second look that a waiting collapse depends on and that finds the always-hidden divider turned off flags it (R5.e)",
        .tags(.negative))
    func secondLookFindsAnItemOff() async throws {
        let rig = await Self.hiddenOpenWithAlwaysHiddenEmpty()
        let divider = try #require(rig.bar.item(.alwaysHiddenDivider))
        rig.bar.slide(.alwaysHiddenDivider, toX: divider.frame.minX - 45)
        rig.controller.click(.toggleHidden)
        // The leftmost item goes off with no window moving, so only the second look reads it.
        divider.visibleValue = false
        #expect(await Self.wait { rig.controller.problem == .missing(.alwaysHiddenDivider) })
        #expect(rig.controller.visibility == .allShown)
    }

    // MARK: - Review F31 to F33 of SPEC-FURL-2026-11-19-005

    @Test(
        "a collapse whose own check reads the icon still moving logs its outcome once the items read in order (F31)",
        .tags(.negative))
    func collapseLogsItsOutcomeAfterTheLook() async throws {
        let rig = await Self.hiddenOpenWithAlwaysHiddenEmpty()
        let before = rig.events.all.count
        // The collapse's own check reads the icon left of the hidden extension, a window macOS has not moved yet.
        rig.bar.slideOnNextPlacement(.icon, by: -1200)
        rig.controller.click(.toggleHidden)
        #expect(await Self.wait { rig.events(after: before).contains(where: Self.isCollapsed) })
        #expect(!rig.events(after: before).contains(.problem(.outOfOrder)))
        #expect(
            rig.events(after: before).filter(Self.isCollapsed) == [
                .collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 1080)
            ])
        #expect(rig.controller.visibility == .collapsed)
    }

    @Test(
        "every zone shown by a click whose own check reads a window still moving is announced once it reads in order (F31)",
        .tags(.negative))
    func everyZoneShownIsAnnouncedAfterTheLook() async throws {
        let rig = await Self.collapsedWithAlwaysHiddenEmpty()
        var announced = 0
        rig.controller.onEveryZoneShown = { announced += 1 }
        rig.bar.slideOnNextPlacement(.alwaysHiddenDivider, by: -45)
        rig.controller.click(.toggleAlwaysHidden)
        #expect(await Self.wait { announced == 1 })
        #expect(rig.controller.visibility == .allShown)
        #expect(rig.controller.problem == nil)
    }

    @Test(
        "a second look that finds an item unplaced, with no collapse waiting, forgets which check read the order wrong (F32)",
        .tags(.negative))
    func secondLookForgetsAStaleCheck() async throws {
        let rig = await Self.collapsedWithAlwaysHiddenEmpty()
        let divider = try #require(rig.bar.item(.alwaysHiddenDivider))
        // The opening's own check reads the always-hidden divider off its place; its second look finds it unplaced.
        rig.bar.slideOnNextPlacement(.alwaysHiddenDivider, by: -45)
        rig.bar.unplaceOnPlacement(.alwaysHiddenDivider, at: 1)
        rig.controller.click(.toggleHidden)
        #expect(await Self.wait { !rig.controller.isChanging && !divider.placed })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.controller.problem == nil)
        // A ⌘-drag then puts the divider right of the hidden pair: an item move reads the order wrong first.
        let before = rig.events.all.count
        rig.bar.holds.remove(.alwaysHiddenDivider)
        divider.placed = true
        rig.bar.move(divider, to: 3)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        let after = rig.events(after: before)
        let flagged = try #require(after.firstIndex(of: .problem(.outOfOrder)))
        #expect(flagged > 0)
        #expect(after[max(flagged - 1, 0)] == .judged(since: .itemMove, windowsWidth: 2560, appliedWidth: 2560))
    }

    @Test(
        "a click that waits for a second look starts afresh, so a recovery after it still collapses (F33)",
        .tags(.negative))
    func waitingClickStartsAfresh() async throws {
        let rig = await Self.hiddenOpenWithAlwaysHiddenEmpty()
        let divider = try #require(rig.bar.item(.alwaysHiddenDivider))
        // A first episode: a ⌘-drag breaks the order, every zone shows, the order comes back, and one recovery runs.
        rig.bar.move(divider, to: 3)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        rig.bar.move(divider, to: 0)
        #expect(await Self.wait { rig.controller.problem == nil && rig.controller.visibility == Self.hiddenShown })
        #expect(await rig.settled())
        // The user then hides Hidden while the order reads wrong again: the click waits, and its look refuses it.
        let before = rig.events.all.count
        rig.bar.move(divider, to: 3)
        rig.controller.click(.toggleHidden)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        rig.bar.move(divider, to: 0)
        #expect(await Self.wait { rig.controller.visibility == .collapsed })
        #expect(Self.causes(rig.events(after: before)).last == .recovered)
    }

    @Test(
        "a refresh of Always hidden's lengths while a collapse waits for its second look still makes the collapse (F33)",
        .tags(.negative))
    func refreshKeepsAWaitingCollapse() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        rig.controller.click(.toggleHidden)
        #expect(await rig.settled())
        // The icon reads left of the hidden extension while macOS moves it: the collapse waits for a second look.
        let icon = try #require(rig.bar.item(.icon)).frame.minX
        rig.bar.slide(.icon, toX: icon - 30)
        rig.controller.click(.toggleHidden)
        #expect(rig.controller.visibility == Self.hiddenShown)
        // A reading meanwhile finds Always hidden empty, and NookBar sets its lengths again.
        rig.controller.noteReading(ZoneReadings.withoutAlwaysHiddenItem)
        #expect(await Self.wait { rig.controller.visibility == .collapsed })
        #expect(rig.controller.problem == nil)
    }
}
