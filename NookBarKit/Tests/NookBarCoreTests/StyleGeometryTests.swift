import Foundation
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

    @Test("R4.a: a pill is its item's frame 2 pt wider each side and 2 pt short of the bar, from the overlay's corner")
    func pills() {
        let overlay = ScreenRect(x: 0, y: 1410, width: 2560, height: 30)
        let frames = [
            ScreenRect(x: 2000, y: 0, width: 24, height: 30), ScreenRect(x: 2030, y: 0, width: 40, height: 30),
            ScreenRect(x: 2080, y: 0, width: 22, height: 30),
        ]
        #expect(
            StyleGeometry.pills(frames: frames, overlay: overlay, barHeight: 30, main: external) == [
                ScreenRect(x: 1998, y: 2, width: 28, height: 26), ScreenRect(x: 2028, y: 2, width: 44, height: 26),
                ScreenRect(x: 2078, y: 2, width: 26, height: 26),
            ])
        // The built-in display's 33 pt bar has its top at y 363 in the coordinates of events.
        let builtInOverlay = ScreenRect(x: 2560, y: 1044, width: 1512, height: 33)
        let clock = ScreenRect(x: 3900, y: 363, width: 30, height: 33)
        #expect(
            StyleGeometry.pills(frames: [clock], overlay: builtInOverlay, barHeight: 33, main: external) == [
                ScreenRect(x: 1338, y: 2, width: 34, height: 29)
            ])
    }

    @Test("R4.b: an item that is not wholly on the overlay's bar gets no pill", .tags(.negative))
    func pillsOffTheBar() {
        let overlay = ScreenRect(x: 0, y: 1410, width: 2560, height: 30)
        let off = [
            // Out of view, left of a collapsed zone.
            ScreenRect(x: -600, y: 0, width: 24, height: 30),
            // Across the display's right edge, on the other display, and under the bar.
            ScreenRect(x: 2550, y: 0, width: 24, height: 30), ScreenRect(x: 3900, y: 363, width: 30, height: 33),
            ScreenRect(x: 2000, y: 40, width: 24, height: 30),
            // No width, or no number.
            ScreenRect(x: 2000, y: 0, width: 0, height: 30), ScreenRect(x: .nan, y: 0, width: 24, height: 30),
        ]
        #expect(StyleGeometry.pills(frames: off, overlay: overlay, barHeight: 30, main: external).isEmpty)
    }

    @Test(
        "R4.e: pills go behind named and Apple's items and NookBar's icon, groups and widgets, never behind the rest",
        .tags(.negative))
    func pillFrames() {
        func item(_ bundle: String?, x: Double, identifier: String? = nil) -> ScannedItem {
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: bundle, identifier: identifier,
                    frame: ScreenRect(x: x, y: 3, width: 24, height: 24)),
                appName: "App")
        }
        let own = "com.lucasvu-labs.nookbar"
        let id = UUID(uuidString: "6F1C2A3B-4D5E-4F60-8172-93A4B5C6D7E8")!
        let items = [
            item("com.example.slack", x: 1700),
            item(nil, x: 1730),
            item(own, x: 1760, identifier: ControlItem.hiddenDivider.identifier),
            item(own, x: 1790, identifier: ControlItem.hiddenExtension.identifier),
            item(own, x: 1820, identifier: OwnItemKind.spacer.identifier(id)),
            item(own, x: 1850, identifier: OwnItemKind.group.identifier(id)),
            item(own, x: 1880, identifier: OwnItemKind.widget.identifier(id)),
            item(own, x: 1910, identifier: ControlItem.icon.identifier),
            item("com.apple.MenuBarAgent", x: 1940),
        ]
        let reading = MenuBarReading(
            scan: MenuBarScan(trusted: true, apps: [], items: items), readAt: .now, readDate: Date())
        #expect(StyleGeometry.pillFrames(in: reading).map(\.minX) == [1700, 1850, 1880, 1910, 1940])
    }
}
