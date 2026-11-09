import NookBarCore
import Testing

@Suite("Menu bar geometry")
struct MenuBarGeometryTests {
    /// The built-in display S0 measured on this Mac: 1512 × 982 pt right of the 2560 pt external display, a 32 pt
    /// menu bar and safe area, and 663.5 pt on each side of the notch.
    private let builtIn = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 950),
        safeAreaTop: 32,
        auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 950, width: 663.5, height: 32),
        auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 950, width: 663.5, height: 32)
    )

    private let external = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410)
    )

    @Test("the built-in display: a 32 pt bar, the notch from x 3223.5 to 3408.5, the secondary bar 36 pt down")
    func builtInDisplay() {
        #expect(MenuBarGeometry.barHeight(of: builtIn) == 32)
        #expect(MenuBarGeometry.notchSpan(of: builtIn) == 3223.5...3408.5)
        #expect(builtIn.frame.maxY - MenuBarGeometry.secondaryBarTop(on: builtIn) == 36)
    }

    @Test("a full-screen app hides the bar, yet the secondary bar stays clear of the notch", .tags(.negative))
    func fullScreenKeepsTheNotchClear() {
        var fullScreen = builtIn
        fullScreen.visibleFrame = fullScreen.frame
        #expect(MenuBarGeometry.barHeight(of: fullScreen) == 32)
        #expect(fullScreen.frame.maxY - MenuBarGeometry.secondaryBarTop(on: fullScreen) == 36)
    }

    @Test("the external display: a 30 pt bar, no notch, the secondary bar 34 pt down")
    func externalDisplay() {
        #expect(MenuBarGeometry.barHeight(of: external) == 30)
        #expect(MenuBarGeometry.notchSpan(of: external) == nil)
        #expect(external.frame.maxY - MenuBarGeometry.secondaryBarTop(on: external) == 34)
    }

    @Test(
        "the secondary bar's frame: 36 pt down on a 32 pt bar, 34 on a 30 pt one, its right edge under its item (R1.d)")
    func secondaryBarFrame() {
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 1512, height: 950), safeAreaTop: 32)
        let frame = MenuBarGeometry.secondaryBarFrame(width: 300, height: 40, anchorMaxX: 1200, on: display)
        #expect(frame == ScreenRect(x: 900, y: 906, width: 300, height: 40))
        let onExternal = MenuBarGeometry.secondaryBarFrame(width: 300, height: 40, anchorMaxX: 2000, on: external)
        #expect(onExternal == ScreenRect(x: 1700, y: 1366, width: 300, height: 40))
        var fullScreen = display
        fullScreen.visibleFrame = fullScreen.frame
        let underTheNotch = MenuBarGeometry.secondaryBarFrame(width: 300, height: 40, anchorMaxX: 1200, on: fullScreen)
        #expect(underTheNotch.maxY == 946)
    }

    @Test("the secondary bar of an item 4 pt from the right edge keeps 8 pt (R1.e)", .tags(.negative))
    func secondaryBarKeepsItsMargin() {
        let frame = MenuBarGeometry.secondaryBarFrame(width: 300, height: 40, anchorMaxX: 2556, on: external)
        #expect(frame == ScreenRect(x: 2252, y: 1366, width: 300, height: 40))
        let onBuiltIn = MenuBarGeometry.secondaryBarFrame(width: 300, height: 40, anchorMaxX: 2600, on: builtIn)
        #expect(onBuiltIn.minX == 2568)
    }

    @Test("a panel near the right edge moves left to keep 8 pt", .tags(.negative))
    func panelKeepsItsMargin() {
        let panel = ScreenRect(x: 2256, y: 1100, width: 300, height: 40)
        let placed = MenuBarGeometry.place(panel, in: external.frame)
        #expect(placed == ScreenRect(x: 2252, y: 1100, width: 300, height: 40))
        let left = MenuBarGeometry.place(ScreenRect(x: -50, y: 1100, width: 300, height: 40), in: external.frame)
        #expect(left.minX == 8)
    }

    @Test("a panel wider than its display is narrowed to the display less 16 pt", .tags(.negative))
    func panelNeverWiderThanItsDisplay() {
        let placed = MenuBarGeometry.place(ScreenRect(x: 2600, y: 900, width: 2000, height: 40), in: builtIn.frame)
        #expect(placed == ScreenRect(x: 2568, y: 900, width: 1496, height: 40))
    }

    @Test("a divider never grows past 1200 pt, and a length that is not a positive number is the shown length")
    func dividerLength() {
        #expect(DividerLength.limited(1201) == 1200)
        #expect(DividerLength.limited(10_000) == 1200)
        #expect(DividerLength.limited(800) == 800)
        #expect(DividerLength.limited(.nan) == DividerLength.shown)
        #expect(DividerLength.limited(-5) == DividerLength.shown)
    }

    @Test("a point in the coordinates of events is on a menu bar when it is in the top of its display (R7)")
    func quartzPoints() {
        let displays = [
            external,
            DisplayMetrics(
                frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
                visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32),
        ]
        #expect(MenuBarGeometry.menuBarContains(quartz: ScreenPoint(x: 1900, y: 15), displays: displays))
        #expect(MenuBarGeometry.menuBarContains(quartz: ScreenPoint(x: 3000, y: 380), displays: displays))
    }

    @Test("a point below a menu bar, or off every display, is not on one", .tags(.negative))
    func quartzPointsOff() {
        #expect(!MenuBarGeometry.menuBarContains(quartz: ScreenPoint(x: 1900, y: 200), displays: [external]))
        #expect(!MenuBarGeometry.menuBarContains(quartz: ScreenPoint(x: 5000, y: 10), displays: [external]))
        #expect(!MenuBarGeometry.menuBarContains(quartz: ScreenPoint(x: 1900, y: 15), displays: []))
    }
}
