import Foundation
import NookBarCore
import Testing

@Suite("Pointer reveal")
struct PointerRevealTests {
    /// The 2560 × 1440 main display with a 30 pt menu bar, in AppKit's coordinates.
    static let display = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))

    /// NookBar's items with every zone collapsed, as AppKit reports them: the hidden pair's extension holds the bar from
    /// x 1100 to 2196, its divider is out of view, the always-hidden pair too.
    static func collapsedFrames() -> [ControlItem: ControlFrame] {
        [
            .hiddenExtension: ControlFrame(
                frame: ScreenRect(x: 1100, y: 1410, width: 1096, height: 30), drawn: true, visible: true),
            .hiddenDivider: ControlFrame(
                frame: ScreenRect(x: 4, y: 1410, width: 1096, height: 30), drawn: false, visible: true),
            .alwaysHiddenExtension: ControlFrame(
                frame: ScreenRect(x: -1000, y: 1410, width: 16, height: 30), drawn: false, visible: true),
            .alwaysHiddenDivider: ControlFrame(
                frame: ScreenRect(x: -1100, y: 1410, width: 17, height: 30), drawn: false, visible: true),
            .icon: ControlFrame(frame: ScreenRect(x: 2196, y: 1410, width: 38, height: 30), drawn: true, visible: true),
        ]
    }

    private let on = MenuBarSettings(revealOnHover: true, revealOnClick: true, revealOnScroll: true)

    @Test("the stretch of collapsed Hidden is the frame of its pair's item in view (R10.a)")
    func stretch() {
        let stretches = PointerReveal.stretches(
            frames: Self.collapsedFrames(), visibility: .collapsed, display: Self.display)
        #expect(stretches == [.hidden: ScreenRect(x: 1100, y: 1410, width: 1096, height: 30)])
        #expect(PointerReveal.zone(atX: 1500, y: 1425, in: stretches, display: Self.display) == .hidden)
    }

    @Test("over another app's item, the app menus or below the bar there is no stretch (R10.c)", .tags(.negative))
    func outside() {
        let stretches = PointerReveal.stretches(
            frames: Self.collapsedFrames(), visibility: .collapsed, display: Self.display)
        #expect(PointerReveal.zone(atX: 600, y: 1425, in: stretches, display: Self.display) == nil)
        #expect(PointerReveal.zone(atX: 2300, y: 1425, in: stretches, display: Self.display) == nil)
        #expect(PointerReveal.zone(atX: 1500, y: 1300, in: stretches, display: Self.display) == nil)
    }

    @Test("a zone that shows has no stretch, so with every zone shown there is none (Q6)", .tags(.negative))
    func shownZone() {
        #expect(
            PointerReveal.stretches(frames: Self.collapsedFrames(), visibility: .allShown, display: Self.display)
                .isEmpty)
    }

    @Test("hover, a click and a scroll up in Hidden's stretch show Hidden while it is collapsed (R10.a)")
    func show() {
        for gesture in [PointerReveal.Gesture.hover, .click, .scroll(deltaY: 3)] {
            #expect(PointerReveal.action(for: gesture, in: .hidden, visibility: .collapsed, settings: on) == .show)
        }
    }

    @Test("a scroll down in a stretch hides Hidden while it shows")
    func hide() {
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        #expect(
            PointerReveal.action(for: .scroll(deltaY: -2), in: .alwaysHidden, visibility: hiddenShown, settings: on)
                == .hide)
        #expect(PointerReveal.action(for: .hover, in: .alwaysHidden, visibility: hiddenShown, settings: on) == nil)
    }

    @Test("a gesture whose setting is off asks for nothing (R10.e)", .tags(.negative))
    func settingOff() {
        let off = MenuBarSettings()
        for gesture in [PointerReveal.Gesture.hover, .click, .scroll(deltaY: 3), .scroll(deltaY: -3)] {
            #expect(PointerReveal.action(for: gesture, in: .hidden, visibility: .collapsed, settings: off) == nil)
        }
    }

    @Test("a second scroll within 400 ms does not count (R10.b)", .tags(.negative))
    func scrollGate() {
        var gate = ScrollGate()
        let start = ContinuousClock.now
        let first = gate.admits(at: start)
        let soon = gate.admits(at: start + .milliseconds(399))
        let later = gate.admits(at: start + .milliseconds(400))
        #expect(first)
        #expect(!soon)
        #expect(later)
    }

    @Test("the hover delay stays within 0.1 to 2 s")
    func delay() {
        #expect(PointerReveal.clamped(50) == 100)
        #expect(PointerReveal.clamped(9_999) == 2_000)
        #expect(PointerReveal.clamped(300) == 300)
    }
}

@Suite("Hotkey latency")
struct HotkeyLatencyTests {
    @Test("the summary gives the median, the nearest-rank 95th percentile and the maximum (R7.a)")
    func summary() throws {
        let samples = (1...30).map(Double.init)
        let summary = try #require(LatencySummary(samples))
        #expect(summary.count == 30)
        #expect(summary.median == 15)
        #expect(summary.p95 == 29)
        #expect(summary.maximum == 30)
        #expect(summary.withinBudget)
        #expect(
            summary.line(for: ShortcutAction.quickSearch.logName)
                == "Shortcut latency: quick-search 30 presses, median 15.0 ms, p95 29.0 ms, max 30.0 ms")
    }

    @Test("an action that takes 60 ms misses the 40 ms budget (R7.c)", .tags(.negative))
    func slow() throws {
        let summary = try #require(LatencySummary(Array(repeating: 60, count: 30)))
        #expect(!summary.withinBudget)
    }

    @Test("no press gives no summary, not a pass (R7.d)", .tags(.negative))
    func noData() {
        #expect(LatencySummary([]) == nil)
        #expect(LatencySummary([.nan]) == nil)
    }
}
