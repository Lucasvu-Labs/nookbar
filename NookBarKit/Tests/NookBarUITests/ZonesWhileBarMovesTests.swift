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
        private var clock = 100.0

        init(zonesAtQuit: ZoneVisibility, settleTime: Duration = .milliseconds(300), realSleep: Bool = false) {
            let bar = FakeMenuBar()
            let ticker = FakeTicker()
            let events = ZonesControllerTests.EventLog()
            let time = FakeTime()
            let icon = bar.makeIcon()
            let controller = ZonesController(
                icon: icon, makeItem: { bar.make($0) }, store: FakeSettingsStore(.zones(zonesAtQuit: zonesAtQuit)),
                windows: FakeMenuBarWindows(), pointerInMenuBar: { false }, otherDisplayWidths: { [] },
                reduceMotion: { false }, ticker: ticker, uncleanStart: false, settleTime: settleTime,
                sleep: { duration in
                    if realSleep {
                        try await Task.sleep(for: duration)
                    } else {
                        try await time.sleep(duration)
                    }
                    await bar.placePending()
                })
            controller.onEvent = { events.all.append($0) }
            self.bar = bar
            self.ticker = ticker
            self.events = events
            self.controller = controller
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
}
