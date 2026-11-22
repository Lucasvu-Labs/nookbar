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

    @Test(
        "R1.a of SPEC-FURL-2026-11-22-002: displays 2560 and 1512 pt wide give the spanning pair, a 1200 pt divider and a 700 pt extension"
    )
    func spanningPairForDisplaySet() {
        let lengths = CollapsedLength()
        let pair = lengths.pair(forWidths: [2560, 1512])
        #expect(
            pair == CollapsedPair(dividerLength: 1200, extensionLength: 700, narrowestWidth: 1512, widestWidth: 2560))
        #expect(pair.isUneven)
        #expect(lengths.pair(forWidths: [1512, 2560]) == pair)
        #expect(lengths.pair(forWidths: [2560, 1920, 1512]) == pair)
        #expect(
            pair.logText(windowsWidth: 1512)
                == "collapsed lengths: divider 1200 pt, extension 700 pt, for displays 1512 to 2560 pt wide; windows on a 1512 pt display"
        )
    }

    @Test(
        "R1 of SPEC-FURL-2026-11-22-002: a display keeps an item up to its ceiling rounded down to 10 pt, 700 pt on 1512 pt"
    )
    func keptLength() {
        #expect(DividerLength.kept(forWidth: 1512) == 700)
        #expect(DividerLength.kept(forWidth: 2560) == 1200)
        #expect(DividerLength.kept(forWidth: 1920) == 900)
        #expect(DividerLength.kept(forWidth: 1728) == 810)
    }

    @Test("R3.a of SPEC-FURL-2026-11-22-002: G11's product layout collapses Hidden with the spanning pair")
    func productLayoutTakesTheSpanningPair() {
        let states = ZoneLayout.states(
            visibility: .collapsed, collapsed: CollapsedLength().pair(forWidths: [2560, 1512]), lines: true,
            alwaysHiddenHasItems: false, alwaysHiddenEmpty: true)
        #expect(states[.hiddenDivider]?.length == 1200)
        #expect(states[.hiddenExtension]?.length == 700)
    }

    @Test("R1.d: one display, or displays with equal lengths, give an even pair", .tags(.negative))
    func evenPairForOneWidth() {
        let lengths = CollapsedLength()
        #expect(lengths.pair(forWidths: [2560]) == .even(1080, width: 2560))
        #expect(lengths.pair(forWidths: [1512]) == .even(637, width: 1512))
        #expect(!lengths.pair(forWidths: [2560, 2560]).isUneven)
        // Both widths at the 1200 pt ceiling: the spanning pair comes out even (SPEC-FURL-2026-11-22-002).
        let wide = lengths.pair(forWidths: [3440, 2560])
        #expect(wide.dividerLength == 1200)
        #expect(!wide.isUneven)
        #expect(lengths.pair(forWidths: []) == .even(1080, width: 2560))
        #expect(lengths.pair(forWidths: [0, .nan]) == .even(1080, width: 2560))
    }

    @Test(
        "R3.a, R3.b of SPEC-FURL-2026-11-20-001, INV3 of SPEC-FURL-2026-11-22-002: each width lowers its own item, and a drop spends the width serving the windows' display"
    )
    func eachWidthLowersOnItsOwn() {
        var lengths = CollapsedLength()
        _ = lengths.noteDropped(forWidth: 2560)
        #expect(lengths.pair(forWidths: [2560, 1512]).dividerLength == 1080)
        #expect(lengths.pair(forWidths: [2560, 1512]).extensionLength == 700)
        _ = lengths.noteDropped(forWidth: 1512)
        #expect(lengths.pair(forWidths: [2560, 1512]).extensionLength == 630)
        let pair = CollapsedLength().pair(forWidths: [2560, 1512])
        #expect(pair.servingWidth(windows: 1512) == 1512)
        #expect(pair.servingWidth(windows: 2560) == 2560)
        #expect(pair.servingWidth(windows: 1920) == 2560)
        #expect(CollapsedPair.even(1080, width: 2560).servingWidth(windows: 2560) == 2560)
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
