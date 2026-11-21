import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Pointer events for the tests: started or not, and the handler to call.
@MainActor
final class FakePointerMonitor: PointerMonitoring {
    var handler: ((PointerEvent) -> Void)?
    var starts = 0
    var watchDrags = false
    var watchDragHistory: [Bool] = []

    var isRunning: Bool { handler != nil }

    func start(_ handler: @escaping (PointerEvent) -> Void) {
        start(handler, watchDrags: false)
    }

    func start(_ handler: @escaping (PointerEvent) -> Void, watchDrags: Bool) {
        starts += 1
        self.watchDrags = watchDrags
        watchDragHistory.append(watchDrags)
        self.handler = handler
    }

    func stop() {
        handler = nil
        watchDrags = false
    }

    func send(_ event: PointerEvent) {
        handler?(event)
    }
}

/// Showing Hidden from the pointer (HIDE-03, R10) over NookBar's collapsed items as AppKit reports them.
@MainActor
@Suite("Pointer reveal")
struct PointerRevealControllerTests {
    final class Rig {
        let settings: FakeSettingsStore
        let monitor = FakePointerMonitor()
        let time = FakeTime()
        var visibility = ZoneVisibility.collapsed
        var blocked = false
        var shows = 0
        var hides = 0
        let controller: PointerRevealController

        init(_ change: (inout MenuBarSettings) -> Void = { _ in }) {
            var stored = NookBarSettings.defaults
            change(&stored.menuBar)
            settings = FakeSettingsStore(stored)
            let time = time
            var rig: Rig?
            controller = PointerRevealController(
                settings: settings, frames: { PointerRevealTestsFrames.collapsed },
                visibility: { rig?.visibility ?? .collapsed }, displays: { [PointerRevealTestsFrames.display] },
                monitor: monitor, now: { time.now() }, sleep: { try await time.sleep($0) })
            rig = self
            controller.onShow = { [unowned self] in self.shows += 1 }
            controller.onHide = { [unowned self] in self.hides += 1 }
            controller.isBlocked = { [unowned self] in self.blocked }
            controller.start()
        }

        /// Lets the hover's wait run: it hops off the main actor and back.
        func settle() async {
            try? await Task.sleep(for: .milliseconds(80))
        }
    }

    @Test("with hover, a click and scrolling all off, no monitor is installed (R10.e)", .tags(.negative))
    func offWhenDisabled() {
        let rig = Rig {
            $0.revealOnHover = false
            $0.revealOnClick = false
            $0.revealOnScroll = false
        }
        #expect(!rig.monitor.isRunning)
        rig.controller.revealOnHover = true
        #expect(rig.monitor.isRunning)
        rig.controller.revealOnHover = false
        #expect(!rig.monitor.isRunning)
    }

    @Test("defaults install the monitor automatically when hover, click and scroll are on (SPEC-5 R2)")
    func defaultsStartMonitor() {
        let rig = Rig()
        #expect(rig.controller.revealOnHover)
        #expect(rig.controller.revealOnClick)
        #expect(rig.controller.revealOnScroll)
        #expect(rig.monitor.isRunning)
    }

    @Test("resting 300 ms in collapsed Hidden's stretch shows Hidden once (R10.a)")
    func hover() async {
        let rig = Rig { $0.revealOnHover = true }
        rig.monitor.send(.moved(x: 1500, y: 1425))
        await rig.settle()
        #expect(rig.shows == 1)
        #expect(rig.time.sleeps.contains(.milliseconds(300)))
        // Still in the same stretch: no second show until the pointer leaves and comes back.
        rig.monitor.send(.moved(x: 1600, y: 1425))
        await rig.settle()
        #expect(rig.shows == 1)
    }

    @Test("leaving the stretch before the delay shows nothing (R10.f)", .tags(.negative))
    func leaveEarly() async {
        let rig = Rig { $0.revealOnHover = true }
        rig.monitor.send(.moved(x: 1500, y: 1425))
        rig.monitor.send(.moved(x: 600, y: 1425))
        await rig.settle()
        #expect(rig.shows == 0)
    }

    @Test("over another app's item, the app menus or below the bar nothing opens (R10.c)", .tags(.negative))
    func outside() async {
        let rig = Rig {
            $0.revealOnHover = true
            $0.revealOnClick = true
        }
        rig.monitor.send(.moved(x: 600, y: 1425))
        rig.monitor.send(.leftDown(x: 2300, y: 1425))
        rig.monitor.send(.moved(x: 1500, y: 1200))
        await rig.settle()
        #expect(rig.shows == 0)
    }

    @Test("a click in the stretch shows Hidden, and a scroll up does too (R10.a)")
    func clickAndScroll() async {
        let rig = Rig {
            $0.revealOnClick = true
            $0.revealOnScroll = true
        }
        rig.monitor.send(.leftDown(x: 1500, y: 1425))
        #expect(rig.shows == 1)
        rig.monitor.send(.moved(x: 600, y: 1425))
        rig.monitor.send(.scrolled(x: 1500, y: 1425, deltaY: 3))
        #expect(rig.shows == 2)
    }

    @Test(
        "a ⌘-press in Hidden's stretch, which starts moving an item, does not show it (R4.a of 11-19-001)",
        .tags(.negative))
    func commandPressDoesNotReveal() async {
        let rig = Rig {
            $0.revealOnClick = true
            $0.revealOnHover = true
        }
        rig.monitor.send(.leftDown(x: 1500, y: 1425, command: true))
        rig.monitor.send(.leftDragged(x: 1530, y: 1425, command: true))
        rig.monitor.send(.leftUp(x: 1530, y: 1425))
        rig.monitor.send(.moved(x: 1532, y: 1425))
        await rig.settle()
        #expect(rig.shows == 0)
        rig.monitor.send(.moved(x: 600, y: 1425))
        rig.monitor.send(.leftDown(x: 1500, y: 1425))
        #expect(rig.shows == 1)
    }

    @Test("a hover already waiting when ⌘ is pressed in Hidden's stretch never opens it (R4.c)", .tags(.negative))
    func commandPressCancelsAWaitingHover() async {
        let rig = Rig {
            $0.revealOnHover = true
            $0.revealOnClick = true
        }
        rig.monitor.send(.moved(x: 1500, y: 1425))
        rig.monitor.send(.leftDown(x: 1500, y: 1425, command: true))
        rig.monitor.send(.leftDragged(x: 1530, y: 1425, command: true))
        await rig.settle()
        #expect(rig.shows == 0)
    }

    @Test("a ⌘-press in the stretch a click hides Hidden from leaves it shown (R4.b)", .tags(.negative))
    func commandPressDoesNotHide() {
        let monitor = FakePointerMonitor()
        let time = FakeTime()
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        var hides = 0
        let controller = PointerRevealController(
            settings: FakeSettingsStore(.defaults), frames: { PointerRevealTestsFrames.collapsed },
            visibility: { visibility }, displays: { [PointerRevealTestsFrames.display] },
            menusEnd: { 500 }, alwaysHiddenEmpty: { true },
            monitor: monitor, now: { time.now() }, sleep: { try await time.sleep($0) })
        controller.onHide = { hides += 1 }
        controller.start()
        monitor.send(.leftDown(x: 600, y: 1425, command: true))
        monitor.send(.leftUp(x: 600, y: 1425))
        #expect(hides == 0)
        monitor.send(.moved(x: 2400, y: 1425))
        monitor.send(.leftDown(x: 600, y: 1425))
        #expect(hides == 1)
    }

    @Test(
        "R3.i of SPEC-FURL-2026-11-21-001: a press left of NookBar's items leaves Hidden shown while compact Always hidden shows items",
        .tags(.negative))
    func pressOverShownAlwaysHiddenItems() {
        let monitor = FakePointerMonitor()
        let time = FakeTime()
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        var hides = 0
        let controller = PointerRevealController(
            settings: FakeSettingsStore(.defaults), frames: { PointerRevealTestsFrames.collapsed },
            visibility: { visibility }, displays: { [PointerRevealTestsFrames.display] },
            menusEnd: { 500 }, alwaysHiddenEmpty: { true }, alwaysHiddenHoldsItems: { true },
            monitor: monitor, now: { time.now() }, sleep: { try await time.sleep($0) })
        controller.onHide = { hides += 1 }
        controller.start()
        monitor.send(.leftDown(x: 600, y: 1425))
        monitor.send(.leftUp(x: 600, y: 1425))
        #expect(hides == 0)
    }

    @Test("R4.a, R4.b of SPEC-FURL-2026-11-19-002: after an arrow collapse, hover waits until the pointer leaves")
    func arrowCollapseSpendsHover() async {
        let rig = Rig {
            $0.revealOnHover = true
            $0.revealOnClick = true
        }
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        rig.visibility = hiddenShown
        rig.monitor.send(.moved(x: 1500, y: 1425))
        // The arrow's press collapses Hidden: the pointer now rests in the stretch that reveals it.
        rig.visibility = .collapsed
        rig.controller.spendGesture()
        rig.monitor.send(.moved(x: 1510, y: 1425))
        await rig.settle()
        #expect(rig.shows == 0)
        rig.monitor.send(.moved(x: 600, y: 1425))
        rig.monitor.send(.moved(x: 1500, y: 1425))
        await rig.settle()
        #expect(rig.shows == 1)
    }

    @Test(
        "R4.c of SPEC-FURL-2026-11-19-002: a second click right after an arrow collapse does not reopen Hidden",
        .tags(.negative))
    func arrowCollapseSpendsClick() async {
        let rig = Rig { $0.revealOnClick = true }
        rig.visibility = .collapsed
        rig.controller.spendGesture()
        rig.monitor.send(.leftDown(x: 1500, y: 1425))
        rig.monitor.send(.leftUp(x: 1500, y: 1425))
        #expect(rig.shows == 0)
        // A scroll still counts.
        rig.monitor.send(.scrolled(x: 1500, y: 1425, deltaY: 3))
        #expect(rig.shows == 1)
    }

    @Test("after an arrow collapse, a click in the stretch that hides Hidden still hides it (review W1)")
    func spentClickStillHides() {
        let monitor = FakePointerMonitor()
        let time = FakeTime()
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        var hides = 0
        let controller = PointerRevealController(
            settings: FakeSettingsStore(.defaults), frames: { PointerRevealTestsFrames.collapsed },
            visibility: { visibility }, displays: { [PointerRevealTestsFrames.display] },
            menusEnd: { 500 }, alwaysHiddenEmpty: { true },
            monitor: monitor, now: { time.now() }, sleep: { try await time.sleep($0) })
        controller.onHide = { hides += 1 }
        controller.start()
        controller.spendGesture()
        monitor.send(.leftDown(x: 600, y: 1425))
        #expect(hides == 1)
    }

    @Test("a spent click ends once the pointer is in a stretch that shows Hidden open (review W1)")
    func spentClickEndsWhenHiddenShows() {
        let rig = Rig { $0.revealOnClick = true }
        rig.visibility = .collapsed
        rig.monitor.send(.moved(x: 1500, y: 1425))
        rig.controller.spendGesture()
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        rig.visibility = hiddenShown
        rig.monitor.send(.moved(x: 1505, y: 1425))
        rig.visibility = .collapsed
        rig.monitor.send(.moved(x: 1510, y: 1425))
        rig.monitor.send(.leftDown(x: 1510, y: 1425))
        #expect(rig.shows == 1)
    }

    @Test("a pointer monitor stopped and started again takes clicks in the stretch again (review F26)")
    func restartClearsSpentClick() {
        let rig = Rig { $0.revealOnClick = true }
        rig.visibility = .collapsed
        rig.controller.spendGesture()
        rig.controller.stop()
        rig.controller.start()
        rig.monitor.send(.leftDown(x: 1500, y: 1425))
        #expect(rig.shows == 1)
    }

    @Test("a scroll down in a collapsed pair's stretch while Hidden shows hides it")
    func scrollDown() {
        let rig = Rig { $0.revealOnScroll = true }
        var shown = ZoneVisibility.collapsed
        shown.show(.hidden)
        rig.visibility = shown
        rig.monitor.send(.scrolled(x: 900, y: 1425, deltaY: -2))
        #expect(rig.hides == 1)
    }

    @Test("a second scroll within 400 ms does not count (R10.b)", .tags(.negative))
    func scrollGate() async throws {
        let rig = Rig { $0.revealOnScroll = true }
        rig.monitor.send(.scrolled(x: 1500, y: 1425, deltaY: 3))
        rig.monitor.send(.moved(x: 600, y: 1425))
        try await rig.time.sleep(.milliseconds(100))
        rig.monitor.send(.scrolled(x: 1500, y: 1425, deltaY: 3))
        #expect(rig.shows == 1)
    }

    @Test("while the secondary bar or Quick Search is open, nothing in the stretch counts (R10.g)", .tags(.negative))
    func blocked() async {
        let rig = Rig {
            $0.revealOnHover = true
            $0.revealOnClick = true
        }
        rig.blocked = true
        rig.monitor.send(.moved(x: 1500, y: 1425))
        rig.monitor.send(.leftDown(x: 1500, y: 1425))
        await rig.settle()
        #expect(rig.shows == 0)
    }

    @Test("an event NookBar posted, with its tag, never reaches the reveal (R10.d, review F5)", .tags(.negative))
    func tagged() throws {
        var received: [PointerEvent] = []
        let types: [NSEvent.EventType] = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        let events = try types.map { type in
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    eventNumber: 0, clickCount: 0, pressure: 0))
        }
        let tagged = MenuBarPointerMonitor(
            isTagged: { _ in true }, pointer: { NSPoint(x: 1500, y: 1425) },
            displays: { [PointerRevealTestsFrames.display] })
        tagged.listen { received.append($0) }
        for event in events {
            tagged.take(event)
        }
        #expect(received.isEmpty)

        let plain = MenuBarPointerMonitor(
            isTagged: { _ in false }, pointer: { NSPoint(x: 1500, y: 1425) },
            displays: { [PointerRevealTestsFrames.display] })
        plain.listen { received.append($0) }
        for event in events {
            plain.take(event)
        }
        #expect(
            received == [
                .moved(x: 1500, y: 1425), .leftDragged(x: 1500, y: 1425), .leftUp(x: 1500, y: 1425),
            ])
    }

    @Test(
        "secondary display empty stretch reveals Hidden, and scroll down hides right after hover without leaving (SPEC-5 R2.b, R2.c)"
    )
    func multiDisplayAndScrollDownAfterHover() async {
        let monitor = FakePointerMonitor()
        let time = FakeTime()
        let second = DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 950), safeAreaTop: 32,
            auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 950, width: 660, height: 32),
            auxiliaryTopRightArea: ScreenRect(x: 3412, y: 950, width: 660, height: 32))
        var visibility = ZoneVisibility.collapsed
        var shows = 0
        var hides = 0
        let controller = PointerRevealController(
            settings: FakeSettingsStore(.defaults), frames: { PointerRevealTestsFrames.collapsed },
            visibility: { visibility }, displays: { [PointerRevealTestsFrames.display, second] },
            menusEnd: { 500 }, alwaysHiddenEmpty: { true },
            monitor: monitor, now: { time.now() }, sleep: { try await time.sleep($0) })
        controller.onShow = {
            shows += 1
            visibility.show(.hidden)
        }
        controller.onHide = {
            hides += 1
            visibility = .collapsed
        }
        controller.start()

        // Secondary display empty bar click reveals Hidden.
        monitor.send(.leftDown(x: 3500, y: 965))
        #expect(shows == 1)

        // Hover on main display after re-collapse -> opens Hidden -> scroll down immediately hides without leaving bar!
        visibility = .collapsed
        monitor.send(.moved(x: 700, y: 1425))
        try? await Task.sleep(for: .milliseconds(80))
        #expect(shows == 2)
        #expect(visibility.isShown(.hidden))
        monitor.send(.scrolled(x: 700, y: 1425, deltaY: -1))
        #expect(hides == 1)
        #expect(visibility == .collapsed)
    }

    @Test("profileLocked monitors left-mouse drags in the menu bar even when reveal toggles are all off (SPEC-5 R5.a)")
    func profileLockedWatchesUserDrags() {
        var off = NookBarSettings.defaults
        off.menuBar.revealOnHover = false
        off.menuBar.revealOnClick = false
        off.menuBar.revealOnScroll = false
        let monitor = FakePointerMonitor()
        var drags = 0
        let controller = PointerRevealController(
            settings: FakeSettingsStore(off), frames: { PointerRevealTestsFrames.collapsed },
            visibility: { .collapsed }, displays: { [PointerRevealTestsFrames.display] }, monitor: monitor)
        controller.start()
        #expect(!monitor.isRunning)
        #expect(!monitor.watchDrags)

        controller.profileLocked = true
        #expect(monitor.isRunning)
        #expect(monitor.watchDrags)
        #expect(monitor.watchDragHistory == [true])
        controller.onUserDragInMenuBar = { drags += 1 }
        #expect(monitor.isRunning)
        #expect(monitor.watchDrags)

        // Click without dragging does not fire.
        monitor.send(.leftDown(x: 2200, y: 1425))
        monitor.send(.leftUp(x: 2200, y: 1425))
        #expect(drags == 0)

        // Dragging below the menu bar does not fire.
        monitor.send(.leftDown(x: 800, y: 500))
        monitor.send(.leftDragged(x: 850, y: 500))
        monitor.send(.leftUp(x: 850, y: 500))
        #expect(drags == 0)

        // A plain drag inside the menu bar, as when sliding into a menu, moves no item and does not fire (review F3).
        monitor.send(.leftDown(x: 2200, y: 1425))
        monitor.send(.leftDragged(x: 2240, y: 1425))
        monitor.send(.leftUp(x: 2240, y: 1425))
        #expect(drags == 0)

        // A ⌘-drag inside the menu bar, the only drag that moves an item, triggers one userDrag callback.
        monitor.send(.leftDown(x: 2200, y: 1425, command: true))
        monitor.send(.leftDragged(x: 2240, y: 1425, command: true))
        monitor.send(.leftUp(x: 2240, y: 1425))
        #expect(drags == 1)

        // Toggling profileLocked while reveal is already active restarts the monitor with updated watchDrags (review F5).
        let revealMonitor = FakePointerMonitor()
        let revealController = PointerRevealController(
            settings: FakeSettingsStore(.defaults), frames: { PointerRevealTestsFrames.collapsed },
            visibility: { .collapsed }, displays: { [PointerRevealTestsFrames.display] },
            monitor: revealMonitor)
        revealController.start()
        #expect(revealMonitor.watchDragHistory == [false])
        revealController.profileLocked = true
        #expect(revealMonitor.watchDragHistory == [false, true])
        revealController.profileLocked = false
        #expect(revealMonitor.watchDragHistory == [false, true, false])
    }

    @Test("unlocked profile still watches user drags when onUserDragInMenuBar is wired and release dips below the bar")
    func unlockedProfileWatchesUserDrags() {
        var off = NookBarSettings.defaults
        off.menuBar.revealOnHover = false
        off.menuBar.revealOnClick = false
        off.menuBar.revealOnScroll = false
        let monitor = FakePointerMonitor()
        var drags = 0
        let controller = PointerRevealController(
            settings: FakeSettingsStore(off), frames: { PointerRevealTestsFrames.collapsed },
            visibility: { .collapsed }, displays: { [PointerRevealTestsFrames.display] },
            onUserDragInMenuBar: { drags += 1 }, monitor: monitor)
        controller.start()
        #expect(monitor.isRunning)
        #expect(monitor.watchDrags)

        // A ⌘-drag of >= 4 pt in the menu bar syncs even when unlocked and when release dips slightly below the bar.
        monitor.send(.leftDown(x: 2200, y: 1425, command: true))
        monitor.send(.leftDragged(x: 2240, y: 1425, command: true))
        monitor.send(.leftUp(x: 2240, y: 1405))
        #expect(drags == 1)

        // The same drag without ⌘ moves no item and does not trigger (review F3).
        monitor.send(.leftDown(x: 2200, y: 1425))
        monitor.send(.leftDragged(x: 2240, y: 1425))
        monitor.send(.leftUp(x: 2240, y: 1405))
        #expect(drags == 1)

        // Starting in the bar then dragging vertically into a menu below (< 4 pt inside bar) does not trigger.
        monitor.send(.leftDown(x: 2200, y: 1425, command: true))
        monitor.send(.leftDragged(x: 2200, y: 1380, command: true))
        monitor.send(.leftUp(x: 2200, y: 1380))
        #expect(drags == 1)
    }

    @Test("MenuBarPointerMonitor says whether ⌘ was held on a press and on a drag (review F3)")
    func monitorReadsCommand() throws {
        var received: [PointerEvent] = []
        let monitor = MenuBarPointerMonitor(
            isTagged: { _ in false }, pointer: { NSPoint(x: 1500, y: 1425) },
            displays: { [PointerRevealTestsFrames.display] })
        monitor.listen { received.append($0) }
        let presses: [(NSEvent.EventType, NSEvent.ModifierFlags)] = [
            (.leftMouseDown, .command), (.leftMouseDragged, .command), (.leftMouseDragged, []),
        ]
        for (type, flags) in presses {
            monitor.take(
                try #require(
                    NSEvent.mouseEvent(
                        with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 0)))
        }
        #expect(
            received == [
                .leftDown(x: 1500, y: 1425, command: true), .leftDragged(x: 1500, y: 1425, command: true),
                .leftDragged(x: 1500, y: 1425),
            ])
    }

    @Test("MenuBarPointerMonitor still delivers leftUp when a bar drag drifts below the bar before release")
    func monitorTracksDragReleasedBelowBar() throws {
        var point = NSPoint(x: 2200, y: 1425)
        var received: [PointerEvent] = []
        let monitor = MenuBarPointerMonitor(
            isTagged: { _ in false }, pointer: { point },
            displays: { [PointerRevealTestsFrames.display] })
        monitor.listen { received.append($0) }

        func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    eventNumber: 0, clickCount: 0, pressure: 0))
        }

        monitor.take(try mouse(.leftMouseDown))
        point = NSPoint(x: 2240, y: 1425)
        monitor.take(try mouse(.leftMouseDragged))
        point = NSPoint(x: 2240, y: 1380)
        monitor.take(try mouse(.leftMouseDragged))
        point = NSPoint(x: 2240, y: 1360)
        monitor.take(try mouse(.leftMouseDragged))
        monitor.take(try mouse(.leftMouseUp))

        #expect(received.last == .leftUp(x: 2240, y: 1360))
    }

    @Test("onBarExited pairs symmetrically with onBarEntered and onShowGesture reports exact Gesture (SPEC-006 R3)")
    func barEnteredExitedAndShowGesture() async {
        let rig = Rig()
        var barEvents: [String] = []
        var gestures: [PointerReveal.Gesture] = []
        rig.controller.onBarEntered = { barEvents.append("enter") }
        rig.controller.onBarExited = { barEvents.append("exit") }
        rig.controller.onShowGesture = { gestures.append($0) }

        rig.monitor.send(.moved(x: 1200, y: 1425))
        await rig.settle()
        #expect(barEvents == ["enter"])
        #expect(gestures == [.hover])
        #expect(rig.shows == 0)

        rig.monitor.send(.moved(x: 1200, y: 900))
        #expect(barEvents == ["enter", "exit"])

        rig.monitor.send(.leftDown(x: 1200, y: 1425))
        #expect(gestures == [.hover, .click])

        rig.monitor.send(.scrolled(x: 1200, y: 1425, deltaY: 1))
        #expect(gestures == [.hover, .click, .scroll(deltaY: 1)])
    }

    @Test(
        "R5.a/R5.b: horizontal two-finger scroll reveals on deltaX <= -2, hides on >= 2, ignores < 2 and tagged events",
        .tags(.negative))
    func horizontalScrollSwipe() async throws {
        let rig = Rig {
            $0.revealOnHover = false
            $0.revealOnClick = false
            $0.revealOnScroll = true
        }
        var gestures: [PointerReveal.Gesture] = []
        rig.controller.onShowGesture = {
            gestures.append($0)
            rig.shows += 1
        }

        // Dominant horizontal jitter < 2 pt is ignored without tripping ScrollGate.
        rig.monitor.send(.scrolled(x: 1500, y: 1425, deltaX: -1.5, deltaY: 0))
        #expect(rig.shows == 0)

        // Swipe left (deltaX <= -2, abs(deltaX) > abs(deltaY)) reveals Hidden.
        rig.monitor.send(.scrolled(x: 1500, y: 1425, deltaX: -8, deltaY: 1))
        #expect(rig.shows == 1)
        #expect(gestures == [.scroll(deltaX: -8, deltaY: 1)])

        // Within 400 ms ScrollGate, another swipe is ignored.
        var shown = ZoneVisibility.collapsed
        shown.show(.hidden)
        rig.visibility = shown
        try await rig.time.sleep(.milliseconds(100))
        rig.monitor.send(.scrolled(x: 900, y: 1425, deltaX: 8, deltaY: 0))
        #expect(rig.hides == 0)

        // Past 400 ms ScrollGate, swipe right (deltaX >= 2) hides Hidden.
        try await rig.time.sleep(.milliseconds(350))
        rig.monitor.send(.scrolled(x: 900, y: 1425, deltaX: 8, deltaY: 0))
        #expect(rig.hides == 1)

        // Pure vertical scroll still works after gate resets.
        rig.visibility = .collapsed
        try await rig.time.sleep(.milliseconds(450))
        rig.monitor.send(.scrolled(x: 1500, y: 1425, deltaX: 0, deltaY: 3))
        #expect(rig.shows == 2)
    }
}

/// The 2560 pt main display and NookBar's items with every zone collapsed: the hidden extension holds the bar from x 1100
/// to 2196, its divider and the always-hidden pair are out of view.
enum PointerRevealTestsFrames {
    static let display = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))

    static let collapsed: [ControlItem: ControlFrame] = [
        .hiddenExtension: ControlFrame(frame: ScreenRect(x: 1100, y: 1410, width: 1096, height: 30)),
        .hiddenDivider: ControlFrame(frame: ScreenRect(x: 4, y: 1410, width: 1096, height: 30), drawn: false),
        .alwaysHiddenExtension: ControlFrame(frame: ScreenRect(x: 800, y: 1410, width: 300, height: 30)),
        .alwaysHiddenDivider: ControlFrame(frame: ScreenRect(x: -1100, y: 1410, width: 17, height: 30), drawn: false),
        .icon: ControlFrame(frame: ScreenRect(x: 2196, y: 1410, width: 38, height: 30)),
    ]
}
