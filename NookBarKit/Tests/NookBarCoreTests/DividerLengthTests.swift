import Foundation
import NookBarCore
import Testing

/// How long a collapsed zone's divider and extension grow on the main display (HIDE-31, R3).
@Suite("Divider length")
struct DividerLengthTests {
    @Test("the ceiling scales S0's 1200 pt by the main display's width, and never passes 1200 pt")
    func ceiling() {
        #expect(DividerLength.ceiling(forWidth: 2560) == 1200)
        #expect(DividerLength.ceiling(forWidth: 1512) == 708.75)
        #expect(DividerLength.ceiling(forWidth: 3008) == 1200)
        #expect(DividerLength.ceiling(forWidth: 0) == 1200)
        #expect(DividerLength.ceiling(forWidth: .nan) == 1200)
    }

    @Test("a collapsed zone starts at 90 % of the ceiling: 1080 pt on 2560 pt, 637 pt on 1512 pt")
    func starting() {
        #expect(DividerLength.starting(forWidth: 2560) == 1080)
        #expect(DividerLength.starting(forWidth: 1512) == 637)
        #expect(DividerLength.lowered(1080) == 972)
        #expect(DividerLength.lined == 9)
        #expect(DividerLength.shown == 1)
    }

    @Test("a dropped length is lowered 10 % at a time, five times per width, then the width is exhausted")
    func lowerings() {
        var lengths = CollapsedLength()
        #expect(lengths.length(forWidth: 2560) == 1080)
        let first = lengths.noteDropped(forWidth: 2560)
        #expect(first)
        #expect(lengths.length(forWidth: 2560) == 972)
        for _ in 0..<4 {
            let lowered = lengths.noteDropped(forWidth: 2560)
            #expect(lowered)
        }
        #expect(lengths.length(forWidth: 2560) == 636)
        #expect(!lengths.isExhausted(forWidth: 2560))
        let sixth = lengths.noteDropped(forWidth: 2560)
        #expect(!sixth)
        #expect(lengths.isExhausted(forWidth: 2560))
        #expect(lengths.length(forWidth: 1512) == 637)
        #expect(!lengths.isExhausted(forWidth: 1512))
    }

    @Test("no length is ever above 1200 pt or the main display's ceiling", .tags(.negative))
    func neverAboveTheCeiling() {
        for width in [800.0, 1280, 1512, 1728, 1920, 2560, 3008, 6016] {
            var lengths = CollapsedLength()
            #expect(lengths.length(forWidth: width) <= DividerLength.ceiling(forWidth: width))
            #expect(lengths.length(forWidth: width) <= DividerLength.maximum)
            _ = lengths.noteDropped(forWidth: width)
            #expect(lengths.length(forWidth: width) < DividerLength.ceiling(forWidth: width))
        }
    }
}

/// Where the pointer is against the menu bar (HIDE-04).
@Suite("Menu bar under the pointer")
struct MenuBarPointerTests {
    /// The two displays measured on this Mac: the 2560 pt main display with its 30 pt bar, and the built-in display
    /// with its notch and 32 pt bar to its right.
    private let main = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
    private let builtIn = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 950), safeAreaTop: 32)

    @Test("the pointer on either display's menu bar is in the menu bar")
    func inside() {
        #expect(MenuBarGeometry.menuBarContains(x: 1200, y: 1430, displays: [main, builtIn]))
        #expect(MenuBarGeometry.menuBarContains(x: 3000, y: 960, displays: [main, builtIn]))
    }

    @Test("the pointer below the bar, or off every display, is not in the menu bar", .tags(.negative))
    func outside() {
        #expect(!MenuBarGeometry.menuBarContains(x: 1200, y: 1400, displays: [main, builtIn]))
        #expect(!MenuBarGeometry.menuBarContains(x: 3000, y: 940, displays: [main, builtIn]))
        #expect(!MenuBarGeometry.menuBarContains(x: -50, y: 1430, displays: [main, builtIn]))
    }

    @Test("a bar macOS hides until the pointer comes still counts its top 24 pt")
    func hiddenBar() {
        let full = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440))
        #expect(MenuBarGeometry.menuBarContains(x: 100, y: 1420, displays: [full]))
        #expect(!MenuBarGeometry.menuBarContains(x: 100, y: 1410, displays: [full]))
    }
}
