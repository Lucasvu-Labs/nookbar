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

    @Test(
        "SPEC-002 R2.a, R2.b: floatingBar insets fullBar, splitCapsules splits around menus/items, clamps notch, and merges when gap < 12 pt"
    )
    func floatingAndSplitCapsules() {
        let overlay = ScreenRect(x: 0, y: 1410, width: 2560, height: 30)
        #expect(StyleGeometry.floatingBar(overlay: overlay, barHeight: 30, horizontalInset: 0, verticalInset: 0) == nil)
        #expect(
            StyleGeometry.floatingBar(overlay: overlay, barHeight: 30, horizontalInset: 6, verticalInset: 2)
                == [ScreenRect(x: 6, y: 2, width: 2548, height: 26)])

        let items = [
            ScreenRect(x: 1980, y: 0, width: 24, height: 30),
            ScreenRect(x: 2020, y: 0, width: 30, height: 30),
        ]
        #expect(
            StyleGeometry.splitCapsules(
                frames: items, menusEnd: 420, overlay: overlay, barHeight: 30, display: external, main: external,
                horizontalInset: 6, verticalInset: 2)
                == [
                    ScreenRect(x: 6, y: 2, width: 422, height: 26),
                    ScreenRect(x: 1972, y: 2, width: 582, height: 26),
                ])

        // Secondary notched display at x = 2560: notch is 3223.5...3408.5 (local 663.5...848.5).
        let builtInOverlay = ScreenRect(x: 2560, y: 1044, width: 1512, height: 33)
        let builtInItem = ScreenRect(x: 3410, y: 363, width: 28, height: 33)
        let notchedCapsules = StyleGeometry.splitCapsules(
            frames: [builtInItem], menusEnd: 700, overlay: builtInOverlay, barHeight: 33,
            display: builtIn, main: external, horizontalInset: 4, verticalInset: 2)
        // Left end clamped to 663.5 - 4 = 659.5 -> width = 655.5; right start clamped to 848.5 + 4 = 852.5 -> width = 1508 - 852.5 = 655.5.
        #expect(
            notchedCapsules == [
                ScreenRect(x: 4, y: 2, width: 655.5, height: 29),
                ScreenRect(x: 852.5, y: 2, width: 655.5, height: 29),
            ])

        // R2.b: when leftEnd (1208) and rightStart (1202) have gap < 12 pt on a non-notched display, merge into 1 capsule.
        let crowdedItem = ScreenRect(x: 1210, y: 0, width: 24, height: 30)
        #expect(
            StyleGeometry.splitCapsules(
                frames: [crowdedItem], menusEnd: 1200, overlay: overlay, barHeight: 30, display: external,
                main: external, horizontalInset: 6, verticalInset: 3)
                == [ScreenRect(x: 6, y: 3, width: 2548, height: 24)])

        // Non-main display menusEnd (right of main at x=2560, and left of main at x=-1512) resolves local menu width cleanly.
        let rightDisplay = DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 952))
        let leftDisplay = DisplayMetrics(
            frame: ScreenRect(x: -1512, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: -1512, y: 0, width: 1512, height: 952))
        let allDisplays = [external, rightDisplay, leftDisplay]
        let mainItem = ScreenRect(x: 1980, y: 0, width: 24, height: 30)
        // Focus on rightDisplay (menusEnd = 2900 -> 340 local + 8 = 348): main left capsule width is 342 (6...348), NOT stretched!
        #expect(
            StyleGeometry.splitCapsules(
                frames: [mainItem], menusEnd: 2900, overlay: overlay, barHeight: 30, display: external,
                main: external, displays: allDisplays, horizontalInset: 6, verticalInset: 2)
                == [ScreenRect(x: 6, y: 2, width: 342, height: 26), ScreenRect(x: 1972, y: 2, width: 582, height: 26)])
        // Focus on leftDisplay (menusEnd = -1150 -> 362 local + 8 = 370): width is 364 (6...370), NOT ignored!
        #expect(
            StyleGeometry.splitCapsules(
                frames: [mainItem], menusEnd: -1150, overlay: overlay, barHeight: 30, display: external,
                main: external, displays: allDisplays, horizontalInset: 6, verticalInset: 2)
                == [ScreenRect(x: 6, y: 2, width: 364, height: 26), ScreenRect(x: 1972, y: 2, width: 582, height: 26)])
    }

    @Test(
        "Split Bar & Pills on notched secondary display project main items and compensate notched left menu width"
    )
    func secondaryNotchedSplitAndPills() {
        let builtInOverlay = ScreenRect(x: 2560, y: 1044, width: 1512, height: 33)
        let displays = [external, builtIn]
        // Items exist only on main (LG): 2200 is 360 pt from main right edge -> projects to 2560 + 1512 - 360 = 3712
        // (local 1152), plus an item at 1800 -> projects inside notch (3312 in 3223.5...3408.5), and off-screen -600.
        let mainItems = [
            ScreenRect(x: -600, y: 0, width: 24, height: 30),
            ScreenRect(x: 1800, y: 0, width: 24, height: 30),
            ScreenRect(x: 2200, y: 0, width: 24, height: 30),
            ScreenRect(x: 2490, y: 0, width: 50, height: 30),
        ]
        let split = StyleGeometry.splitCapsules(
            frames: mainItems, menusEnd: 337, overlay: builtInOverlay, barHeight: 33,
            display: builtIn, main: external, displays: displays, horizontalInset: 6, verticalInset: 3)
        // Left capsule expands past Help (~387 pt) on notched MacBook, and right capsule draws around projected items!
        #expect(split.count == 2)
        if split.count == 2 {
            #expect(split[0].minX == 6)
            #expect(split[0].maxX >= 390)
            #expect(split[0].maxX <= 659.5)
            // Projected 1800 -> local 752 (inside notch) clamps right capsule cleanly after notch (852.5...1506).
            #expect(split[1] == ScreenRect(x: 852.5, y: 3, width: 653.5, height: 27))
        }
        // Negative: hidden off-screen item (-600) alone never conjures a fake right capsule on MacBook.
        let hiddenOnly = StyleGeometry.splitCapsules(
            frames: [ScreenRect(x: -600, y: 0, width: 24, height: 30)], menusEnd: 337, overlay: builtInOverlay,
            barHeight: 33, display: builtIn, main: external, displays: displays, horizontalInset: 6, verticalInset: 3)
        #expect(hiddenOnly.count == 1)

        // Frosted Pills on MacBook project visible main items right of notch, skipping notch/off-screen items.
        let pills = StyleGeometry.pills(
            frames: mainItems, overlay: builtInOverlay, barHeight: 33, main: external,
            display: builtIn, displays: displays)
        #expect(
            pills == [
                ScreenRect(x: 1150, y: 2, width: 28, height: 29),
                ScreenRect(x: 1440, y: 2, width: 54, height: 29),
            ])
    }
}
