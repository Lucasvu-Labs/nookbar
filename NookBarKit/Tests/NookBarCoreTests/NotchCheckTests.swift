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
        ItemKey(bundleIdentifier: "com.example." + name)!
    }

    private func item(_ bundle: String?, x: Double, width: Double = 22, identifier: String? = nil) -> ScannedItem {
        ScannedItem(
            reading: ItemReading(
                bundleIdentifier: bundle, identifier: identifier,
                frame: ScreenRect(x: x, y: 4, width: width, height: 22)),
            appName: "App")
    }

    private func app(_ name: String, x: Double, width: Double = 22) -> ScannedItem {
        item("com.example." + name, x: x, width: width)
    }

    private func control(_ control: ControlItem, x: Double) -> ScannedItem {
        item(Self.own, x: x, width: control == .icon ? 24 : 1, identifier: control.identifier)
    }

    /// NookBar's four dividers and extensions from `x`, then its icon at `icon`.
    private func controls(from x: Double, icon: Double) -> [ScannedItem] {
        [
            control(.alwaysHiddenDivider, x: x), control(.alwaysHiddenExtension, x: x + 5),
            control(.hiddenDivider, x: x + 10), control(.hiddenExtension, x: x + 15), control(.icon, x: icon),
        ]
    }

    private func reading(_ items: [ScannedItem]) -> MenuBarReading {
        MenuBarReading(
            scan: MenuBarScan(trusted: true, apps: [], items: items), readAt: .now, readDate: Date(), zonesShown: false)
    }

    @Test("R2.a: on the built-in main display, a Visible item at x 820 to 842 is under the notch")
    func underTheNotchOnItsDisplay() {
        let found = NotchCheck.check(
            reading(
                controls(from: 560, icon: 630) + [
                    app("a", x: 820), app("b", x: 870), item("com.apple.MenuBarAgent", x: 1400, width: 60),
                ]),
            displays: [builtInMain])
        #expect(found == NotchCheck.Result(iconFound: true, visible: 2, keys: [key("a")]))
    }

    @Test("R2.b: a Visible item 708 to 730 pt from the main display's right edge is under the built-in display's notch")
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

    @Test("R2.c: an item projected wholly left of x 3223.5, or ending right at it, stays", .tags(.negative))
    func leftOfTheNotchStays() {
        let wholly = NotchCheck.check(
            reading(controls(from: 1500, icon: 1600) + [app("c", x: 1680, width: 24)]),
            displays: [external, builtInBeside])
        #expect(wholly == NotchCheck.Result(iconFound: true, visible: 1, keys: []))
        let touching = NotchCheck.check(
            reading(controls(from: 1500, icon: 1600) + [app("d", x: 1687.5, width: 24)]),
            displays: [external, builtInBeside])
        #expect(touching == NotchCheck.Result(iconFound: true, visible: 1, keys: []))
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
        "R2.e: the clock, a system item, an item known only by position, NookBar's own and an Always hidden item stay",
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
        #expect(found == NotchCheck.Result(iconFound: true, visible: 1, keys: []))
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
