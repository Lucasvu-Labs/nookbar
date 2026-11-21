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
        let off = MenuBarSettings(revealOnHover: false, revealOnClick: false, revealOnScroll: false)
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

    @Test("empty stretch reaches menusEnd + 4 on main display and covers secondary displays (SPEC-5 R2.b)")
    func emptyStretchAndMultiDisplay() {
        let stretches = PointerReveal.stretches(
            frames: Self.collapsedFrames(), visibility: .collapsed, display: Self.display, menusEnd: 500)
        #expect(stretches == [.hidden: ScreenRect(x: 504, y: 1410, width: 1692, height: 30)])

        let second = DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 950), safeAreaTop: 32,
            auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 950, width: 660, height: 32),
            auxiliaryTopRightArea: ScreenRect(x: 3412, y: 950, width: 660, height: 32))
        let secondaryWithMenus = PointerReveal.stretches(
            frames: Self.collapsedFrames(), visibility: .collapsed, display: second, menusEnd: 2900,
            mainDisplay: Self.display)
        #expect(secondaryWithMenus[.hidden]?.minX == 3412)
        #expect((secondaryWithMenus[.hidden]?.width ?? 0) > 200)
    }

    @Test(
        "secondary display ignores undrawn, hidden, or zero-width main anchors when computing rightReserved (review F2)"
    )
    func secondaryIgnoresUndrawnOrHiddenIcon() {
        let second = DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 950), safeAreaTop: 32,
            auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 950, width: 660, height: 32),
            auxiliaryTopRightArea: ScreenRect(x: 3412, y: 950, width: 660, height: 32))
        let undrawnMain: [ControlItem: ControlFrame] = [
            .icon: ControlFrame(frame: .zero, drawn: false, visible: true),
            .hiddenExtension: ControlFrame(frame: .zero, drawn: true, visible: true),
        ]
        let fallback = PointerReveal.stretches(
            frames: undrawnMain, visibility: .collapsed, display: second, menusEnd: 2900, mainDisplay: Self.display)
        #expect(fallback[.hidden] == ScreenRect(x: 3412, y: 950, width: 420, height: 32))

        let hiddenIconValidExt: [ControlItem: ControlFrame] = [
            .icon: ControlFrame(frame: .zero, drawn: true, visible: false),
            .hiddenExtension: ControlFrame(
                frame: ScreenRect(x: 2100, y: 1410, width: 100, height: 30), drawn: true, visible: true),
        ]
        let fromExt = PointerReveal.stretches(
            frames: hiddenIconValidExt, visibility: .collapsed, display: second, menusEnd: 2900,
            mainDisplay: Self.display)
        #expect(fromExt[.hidden] == ScreenRect(x: 3412, y: 950, width: 200, height: 32))
    }

    @Test(
        "vertically stacked secondary displays overlapping main X range ignore main-display control frames (review F7)"
    )
    func verticallyStackedSecondaryDisplayIgnoresPrimaryFrames() {
        let below = DisplayMetrics(
            frame: ScreenRect(x: 500, y: -982, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 500, y: -982, width: 1512, height: 950), safeAreaTop: 32)
        let above = DisplayMetrics(
            frame: ScreenRect(x: 500, y: 1440, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 500, y: 1440, width: 1512, height: 950), safeAreaTop: 32)
        // Primary display collapsedFrames have hiddenExtension on [1100..<2196) at y=1410, overlapping [500..<2012) in X.
        for secondary in [below, above] {
            let stretches = PointerReveal.stretches(
                frames: Self.collapsedFrames(), visibility: .collapsed, display: secondary, menusEnd: nil,
                mainDisplay: Self.display)
            let expectedLeft = 500.0 + 1512.0 * 0.35
            let expectedRight = 2012.0 - 364.0
            let expectedBarY = secondary.frame.maxY - 32.0
            #expect(
                stretches[.hidden]
                    == ScreenRect(
                        x: expectedLeft, y: expectedBarY, width: expectedRight - expectedLeft, height: 32))
        }
    }

    @Test(
        "while Hidden is shown, scroll down hides across empty bar and click hides only left of drawn controls (SPEC-5 R2.c)"
    )
    func collapseWhileShownTargets() throws {
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        let shownFrames: [ControlItem: ControlFrame] = [
            .alwaysHiddenDivider: ControlFrame(frame: ScreenRect(x: 1900, y: 1410, width: 17, height: 30), drawn: true),
            .alwaysHiddenExtension: ControlFrame(
                frame: ScreenRect(x: 1917, y: 1410, width: 16, height: 30), drawn: true),
            .hiddenDivider: ControlFrame(frame: ScreenRect(x: 1933, y: 1410, width: 25, height: 30), drawn: true),
            .hiddenExtension: ControlFrame(frame: ScreenRect(x: 1958, y: 1410, width: 16, height: 30), drawn: true),
            .icon: ControlFrame(frame: ScreenRect(x: 1974, y: 1410, width: 40, height: 30), drawn: true),
        ]
        let targets = PointerReveal.targets(
            frames: shownFrames, visibility: hiddenShown, display: Self.display, menusEnd: 500, alwaysHiddenEmpty: true)
        let target = try #require(PointerReveal.target(atX: 1920, y: 1425, in: targets, display: Self.display))
        #expect(
            PointerReveal.action(for: .scroll(deltaY: -1), hitting: target, visibility: hiddenShown, settings: on)
                == .hide)
        #expect(PointerReveal.action(for: .hover, hitting: target, visibility: hiddenShown, settings: on) == nil)
        // Clicking over drawn divider/item (x = 1920 >= 1900) does NOT collapse; clicking genuine empty bar left of 1900 (x = 700) DOES.
        #expect(PointerReveal.action(for: .click, hitting: target, visibility: hiddenShown, settings: on) == nil)
        let emptyTarget = try #require(PointerReveal.target(atX: 700, y: 1425, in: targets, display: Self.display))
        #expect(PointerReveal.action(for: .click, hitting: emptyTarget, visibility: hiddenShown, settings: on) == .hide)
    }

    @Test(
        "R3.i of SPEC-FURL-2026-11-21-001: while Always hidden is compact but holds items it shows, a click left of NookBar's items hides nothing; a scroll still does"
    )
    func compactAlwaysHiddenWithItemsKeepsClicks() throws {
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        let shownFrames: [ControlItem: ControlFrame] = [
            .alwaysHiddenDivider: ControlFrame(frame: ScreenRect(x: 1900, y: 1410, width: 17, height: 30), drawn: true),
            .alwaysHiddenExtension: ControlFrame(
                frame: ScreenRect(x: 1917, y: 1410, width: 16, height: 30), drawn: true),
            .hiddenDivider: ControlFrame(frame: ScreenRect(x: 1933, y: 1410, width: 25, height: 30), drawn: true),
            .hiddenExtension: ControlFrame(frame: ScreenRect(x: 1958, y: 1410, width: 16, height: 30), drawn: true),
            .icon: ControlFrame(frame: ScreenRect(x: 1974, y: 1410, width: 40, height: 30), drawn: true),
        ]
        let targets = PointerReveal.targets(
            frames: shownFrames, visibility: hiddenShown, display: Self.display, menusEnd: 500, alwaysHiddenEmpty: true,
            alwaysHiddenHoldsItems: true)
        // Another app's item Always hidden shows, at x 1800, and the bar left of it.
        for x in [1800.0, 700] {
            let target = try #require(PointerReveal.target(atX: x, y: 1425, in: targets, display: Self.display))
            #expect(PointerReveal.action(for: .click, hitting: target, visibility: hiddenShown, settings: on) == nil)
            #expect(
                PointerReveal.action(for: .scroll(deltaY: -1), hitting: target, visibility: hiddenShown, settings: on)
                    == .hide)
        }
    }

    @Test(
        "horizontal 2-finger swipe shows on deltaX <= -2, hides on deltaX >= 2, ignores tiny jitter, and keeps vertical scroll (SPEC-001 R5.a, R5.b)",
        .tags(.negative)
    )
    func horizontalSwipeAndVerticalScrollPriority() throws {
        let collapsedTargets = PointerReveal.targets(
            frames: Self.collapsedFrames(), visibility: .collapsed, display: Self.display, menusEnd: 500)
        let revealTarget = try #require(
            PointerReveal.target(atX: 1500, y: 1425, in: collapsedTargets, display: Self.display))
        #expect(
            PointerReveal.action(
                for: .scroll(deltaX: -8, deltaY: 1), hitting: revealTarget, visibility: .collapsed, settings: on)
                == .show)
        #expect(
            PointerReveal.action(
                for: .scroll(deltaX: -1.5, deltaY: 0), hitting: revealTarget, visibility: .collapsed, settings: on)
                == nil)
        #expect(
            PointerReveal.action(
                for: .scroll(deltaX: 0, deltaY: 3), hitting: revealTarget, visibility: .collapsed, settings: on)
                == .show)

        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        let shownTargets = PointerReveal.targets(
            frames: Self.collapsedFrames(), visibility: hiddenShown, display: Self.display, menusEnd: 500)
        let collapseTarget = try #require(
            PointerReveal.target(atX: 1500, y: 1425, in: shownTargets, display: Self.display))
        #expect(
            PointerReveal.action(
                for: .scroll(deltaX: 8, deltaY: 0), hitting: collapseTarget, visibility: hiddenShown, settings: on)
                == .hide)
        #expect(
            PointerReveal.action(
                for: .scroll(deltaX: 1.5, deltaY: 0), hitting: collapseTarget, visibility: hiddenShown, settings: on)
                == nil)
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
