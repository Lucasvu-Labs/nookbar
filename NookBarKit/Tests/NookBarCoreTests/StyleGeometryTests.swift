import NookBarCore
import Testing

@Suite("Style geometry")
struct StyleGeometryTests {
    /// The 2560 × 1440 pt main display at the origin, with a 30 pt menu bar.
    private let external = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
    /// The built-in display right of it, as slice 10 measured it: a 32 pt bar and safe area.
    private let builtIn = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32,
        auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 1045, width: 663.5, height: 32),
        auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 1045, width: 663.5, height: 32))

    @Test("R1.a: on the external display the overlay is the 30 pt bar at the top")
    func externalBar() {
        let windowBar = ScreenRect(x: 0, y: 0, width: 2560, height: 30)
        #expect(
            StyleGeometry.overlayFrame(on: external, menuBarWindow: windowBar, shadow: false)
                == ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
    }

    @Test("R1.b: on the built-in display the overlay covers the Window Server's 33 pt bar")
    func builtInBar() {
        // In the window list's coordinates the built-in display's top is 1440 - 1077 = 363 pt down.
        #expect(
            StyleGeometry.listBounds(of: builtIn, main: external)
                == ScreenRect(x: 2560, y: 363, width: 1512, height: 982))
        let windowBar = ScreenRect(x: 2560, y: 363, width: 1512, height: 33)
        #expect(
            StyleGeometry.overlayFrame(on: builtIn, menuBarWindow: windowBar, shadow: false)
                == ScreenRect(x: 2560, y: 1044, width: 1512, height: 33))
    }

    @Test("R1.c: a menu bar window 40 pt tall, or none, leaves the overlay at the 32 pt bar", .tags(.negative))
    func oddWindowBar() {
        let tall = ScreenRect(x: 2560, y: 363, width: 1512, height: 40)
        let bar = ScreenRect(x: 2560, y: 1045, width: 1512, height: 32)
        #expect(StyleGeometry.overlayFrame(on: builtIn, menuBarWindow: tall, shadow: false) == bar)
        #expect(StyleGeometry.overlayFrame(on: builtIn, menuBarWindow: nil, shadow: false) == bar)
    }

    @Test("R1.d: a menu bar that hides itself gets no overlay, even while its window shows", .tags(.negative))
    func hiddenBar() {
        var autoHide = external
        autoHide.visibleFrame = autoHide.frame
        #expect(!StyleGeometry.paints(on: autoHide))
        // The built-in display's safe area keeps MenuBarGeometry's bar at 32 pt while the bar hides itself.
        var builtInAutoHide = builtIn
        builtInAutoHide.visibleFrame = builtInAutoHide.frame
        #expect(MenuBarGeometry.barHeight(of: builtInAutoHide) == 32)
        #expect(!StyleGeometry.paints(on: builtInAutoHide))
        #expect(StyleGeometry.paints(on: external))
        #expect(StyleGeometry.paints(on: builtIn))
    }

    @Test("R3.f: with the shadow on a 30 pt bar the overlay is 34 pt tall, its top at the display's top")
    func shadowFrame() {
        let frame = StyleGeometry.overlayFrame(on: external, menuBarWindow: nil, shadow: true)
        #expect(frame == ScreenRect(x: 0, y: 1406, width: 2560, height: 34))
        #expect(frame.maxY == 1440)
        // The secondary bar's top, 4 pt under the menu bar, is where the shadow ends.
        #expect(MenuBarGeometry.secondaryBarTop(on: external) == frame.minY)
    }

    @Test("R3.f: with the shadow off the overlay is exactly the bar", .tags(.negative))
    func noShadowFrame() {
        #expect(StyleGeometry.overlayFrame(on: external, menuBarWindow: nil, shadow: false).height == 30)
    }
}
