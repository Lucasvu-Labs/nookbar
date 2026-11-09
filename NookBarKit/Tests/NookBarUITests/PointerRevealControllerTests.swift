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

    var isRunning: Bool { handler != nil }

    func start(_ handler: @escaping (PointerEvent) -> Void) {
        starts += 1
        self.handler = handler
    }

    func stop() {
        handler = nil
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
                visibility: { rig?.visibility ?? .collapsed }, display: { PointerRevealTestsFrames.display },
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
    func offByDefault() {
        let rig = Rig()
        #expect(!rig.monitor.isRunning)
        rig.controller.revealOnHover = true
        #expect(rig.monitor.isRunning)
        rig.controller.revealOnHover = false
        #expect(!rig.monitor.isRunning)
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

    @Test("an event NookBar posted, with its tag, never reaches the reveal (R10.d)", .tags(.negative))
    func tagged() throws {
        var received: [PointerEvent] = []
        let event = try #require(
            NSEvent.mouseEvent(
                with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, clickCount: 0, pressure: 0))
        let tagged = MenuBarPointerMonitor(
            isTagged: { _ in true }, pointer: { NSPoint(x: 1500, y: 1425) },
            screens: { [NSRect(x: 0, y: 0, width: 2560, height: 1440)] })
        tagged.listen { received.append($0) }
        tagged.take(event)
        #expect(received.isEmpty)
        let plain = MenuBarPointerMonitor(
            isTagged: { _ in false }, pointer: { NSPoint(x: 1500, y: 1425) },
            screens: { [NSRect(x: 0, y: 0, width: 2560, height: 1440)] })
        plain.listen { received.append($0) }
        plain.take(event)
        #expect(received == [.moved(x: 1500, y: 1425)])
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
