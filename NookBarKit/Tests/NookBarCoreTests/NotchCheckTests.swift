import Foundation
import NookBarCore
import Testing

/// HIDE-08 (R2 of SPEC-FURL-2026-11-10-001): which Visible items a reading shows under a display's notch, on that display
/// or projected onto it from the main display's menu bar.
@Suite("Notch check")
struct NotchCheckTests {
    private static let own = "com.lucasvu-labs.nookbar"

    /// The built-in display as the main display: x 0 to 1512, its notch from 663.5 to 848.5.
    private let builtInMain = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 1512, height: 950),
        safeAreaTop: 32,
        auxiliaryTopLeftArea: ScreenRect(x: 0, y: 950, width: 663.5, height: 32),
        auxiliaryTopRightArea: ScreenRect(x: 848.5, y: 950, width: 663.5, height: 32)
    )

    /// The 2560 pt main display, with no notch.
    private let external = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))

    /// The built-in display right of the 2560 pt one, as this Mac reports it: its notch from 3223.5 to 3408.5.
    private let builtInBeside = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950),
        safeAreaTop: 32,
        auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 1045, width: 663.5, height: 32),
        auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 1045, width: 663.5, height: 32)
    )

    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(bundleIdentifier: "com.example." + name))
    }

    /// An item at `x`, `y` 4 on the main display's menu bar, or 367 on that of the built-in display beside it.
    private func item(
        _ bundle: String?, x: Double, y: Double = 4, width: Double = 22, identifier: String? = nil
    ) -> ScannedItem {
        ScannedItem(
            reading: ItemReading(
                bundleIdentifier: bundle, identifier: identifier,
                frame: ScreenRect(x: x, y: y, width: width, height: 22)),
            appName: "App")
    }

    private func app(_ name: String, x: Double, y: Double = 4, width: Double = 22) -> ScannedItem {
        item("com.example." + name, x: x, y: y, width: width)
    }

    private func control(_ control: ControlItem, x: Double, y: Double = 4) -> ScannedItem {
        item(Self.own, x: x, y: y, width: control == .icon ? 24 : 1, identifier: control.identifier)
    }

    /// NookBar's four dividers and extensions from `x`, then its icon at `icon`.
    private func controls(from x: Double, icon: Double, y: Double = 4) -> [ScannedItem] {
        [
            control(.alwaysHiddenDivider, x: x, y: y), control(.alwaysHiddenExtension, x: x + 5, y: y),
            control(.hiddenDivider, x: x + 10, y: y), control(.hiddenExtension, x: x + 15, y: y),
            control(.icon, x: icon, y: y),
        ]
    }

    /// A system item, which never moves.
    private func system(x: Double, y: Double = 4, width: Double) -> ScannedItem {
        item("com.apple.MenuBarAgent", x: x, y: y, width: width)
    }

    /// The owner's reading on the LG of 2026-11-20 14:28:58, in shape: NookBar's icon at x 1869, 24 pt wide, then nine
    /// items of other apps and three system items, 14 pt apart, up to x 2547: 691 pt from the icon to the right edge.
    /// `first` is the item next to the icon.
    private func lgReading(first: ScannedItem? = nil) -> MenuBarReading {
        let apps: [(String, Double, Double)] = [
            ("v2", 1943, 22), ("v3", 1979, 70), ("v4", 2063, 22), ("v5", 2099, 22), ("v6", 2135, 22),
            ("v7", 2171, 22), ("v8", 2207, 22), ("v9", 2243, 22),
        ]
        return reading(
            controls(from: 1795, icon: 1869) + [first ?? app("v1", x: 1907)]
                + apps.map { app($0.0, x: $0.1, width: $0.2) }
                + [system(x: 2279, width: 60), system(x: 2353, width: 30), system(x: 2397, width: 150)])
    }

    private func reading(_ items: [ScannedItem]) -> MenuBarReading {
        MenuBarReading(
            scan: MenuBarScan(trusted: true, apps: [], items: items), readAt: .now, readDate: Date(), zonesShown: false)
    }

    @Test(
        "R4.a of SPEC-FURL-2026-11-20-003: read on the LG, the three items next to the icon move: 691, 655, 619, 535 pt"
    )
    func lgReadingMovesThree() {
        let found = NotchCheck.check(lgReading(), displays: [external, builtInBeside])
        #expect(found == NotchCheck.Result(iconFound: true, visible: 9, keys: [key("v1"), key("v2"), key("v3")]))
    }

    @Test(
        "R4.b of SPEC-FURL-2026-11-20-003: read on the built-in display, the two items left of the notch and the next one move"
    )
    func builtInReadingMovesThree() {
        let y = 367.0
        let right: [(String, Double, Double)] = [
            ("v3", 3480, 70), ("v4", 3564, 22), ("v5", 3600, 22), ("v6", 3636, 22), ("v7", 3672, 22),
            ("v8", 3708, 22), ("v9", 3744, 22),
        ]
        let systems = [
            system(x: 3780, y: y, width: 60), system(x: 3854, y: y, width: 30), system(x: 3898, y: y, width: 150),
        ]
        let found = NotchCheck.check(
            reading(
                controls(from: 3030, icon: 3107, y: y) + [app("v1", x: 3145, y: y), app("v2", x: 3181, y: y)]
                    + right.map { app($0.0, x: $0.1, y: y, width: $0.2) } + systems),
            displays: [external, builtInBeside])
        #expect(found == NotchCheck.Result(iconFound: true, visible: 9, keys: [key("v1"), key("v2"), key("v3")]))
    }

    @Test(
        "R4.d of SPEC-FURL-2026-11-20-003: a locked item next to the icon stays, and the items after it move instead",
        .tags(.negative))
    func lockedNextToTheIcon() {
        let clock = item("com.apple.controlcenter", x: 1907, identifier: "com.apple.menuextra.clock")
        let found = NotchCheck.check(lgReading(first: clock), displays: [external, builtInBeside])
        #expect(found == NotchCheck.Result(iconFound: true, visible: 8, keys: [key("v2"), key("v3")]))
    }

    @Test(
        "R2.b, R4: a Visible item 708 to 730 pt from the main display's right edge lands under the built-in display's notch"
    )
    func projectedOntoTheNotch() {
        let found = NotchCheck.check(
            reading(controls(from: 1700, icon: 1780) + [app("b", x: 1830), app("e", x: 2000, width: 24)]),
            displays: [external, builtInBeside])
        #expect(found == NotchCheck.Result(iconFound: true, visible: 2, keys: [key("b")]))
        #expect(
            NotchCheck.span(of: ScreenRect(x: 1830, y: 4, width: 22, height: 22), from: external, on: builtInBeside)
                == 3342...3364)
        #expect(
            NotchCheck.span(of: ScreenRect(x: 820, y: 4, width: 22, height: 22), from: builtInMain, on: builtInMain)
                == 820...842)
    }

    @Test(
        "R4.c of SPEC-FURL-2026-11-20-003: an icon and items that take 600 pt fit the built-in display's 615.5 pt",
        .tags(.negative))
    func fitsRightOfTheNotch() {
        let found = NotchCheck.check(
            reading(controls(from: 1900, icon: 1960) + [app("c", x: 1998), system(x: 2034, width: 500)]),
            displays: [external, builtInBeside])
        #expect(found == NotchCheck.Result(iconFound: true, visible: 1, keys: []))
    }

    @Test("R2.d: with no display that has a notch, nothing is under one", .tags(.negative))
    func noNotchNoItems() {
        var flat = builtInMain
        flat.safeAreaTop = 0
        flat.auxiliaryTopLeftArea = nil
        flat.auxiliaryTopRightArea = nil
        let onFlat = NotchCheck.check(
            reading(controls(from: 560, icon: 630) + [app("a", x: 820)]), displays: [flat])
        #expect(onFlat.keys.isEmpty)
        let onExternal = NotchCheck.check(
            reading(controls(from: 1700, icon: 1780) + [app("b", x: 1830)]), displays: [external])
        #expect(onExternal.keys.isEmpty)
    }

    @Test(
        "R2.e, R4: the clock, a system item, an item known only by position, NookBar's own and an Always hidden item stay",
        .tags(.negative))
    func neverMoved() {
        let found = NotchCheck.check(
            reading([
                app("x", x: 670),
                control(.alwaysHiddenDivider, x: 700), control(.alwaysHiddenExtension, x: 705),
                control(.hiddenDivider, x: 710), control(.hiddenExtension, x: 715), control(.icon, x: 720),
                // One of NookBar's own spacers right of the icon, under the notch (review F4).
                item(Self.own, x: 748, width: 8, identifier: ItemIdentity.ownIdentifierPrefix + "spacer.F4"),
                item("com.apple.controlcenter", x: 760, identifier: "com.apple.menuextra.clock"),
                item("com.apple.MenuBarAgent", x: 790),
                item(nil, x: 815),
                app("f", x: 900),
            ]),
            displays: [builtInMain])
        // The icon sits under the notch, so the one item that may move does (R4 of SPEC-FURL-2026-11-20-003).
        #expect(found == NotchCheck.Result(iconFound: true, visible: 1, keys: [key("f")]))
    }

    @Test("R2.i: a reading without NookBar's icon checks nothing", .tags(.negative))
    func noIcon() {
        let found = NotchCheck.check(
            reading([app("a", x: 820), item("com.apple.MenuBarAgent", x: 1400, width: 60)]), displays: [builtInMain])
        #expect(found == NotchCheck.Result(iconFound: false, visible: 0, keys: []))
    }

    @Test("an item off every display's menu bar is not under a notch", .tags(.negative))
    func offTheMenuBar() {
        let below = ScannedItem(
            reading: ItemReading(
                bundleIdentifier: "com.example.a", frame: ScreenRect(x: 820, y: 400, width: 22, height: 22)),
            appName: "A")
        let found = NotchCheck.check(reading(controls(from: 560, icon: 630) + [below]), displays: [builtInMain])
        #expect(found.keys.isEmpty)
    }
}
