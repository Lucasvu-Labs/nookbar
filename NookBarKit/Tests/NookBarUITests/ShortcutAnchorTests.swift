import NookBarCore
import Testing

@testable import NookBarUI

/// Where the Secondary Bar shortcut opens the bar (R5, R5.f of slice 7): under NookBar's icon when it shows on the
/// display under the pointer, otherwise 8 pt from the right end of that display's menu bar.
@Suite("Shortcut anchor")
struct ShortcutAnchorTests {
    static let main = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
    static let side = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 949))
    static let icon = BarAnchor(frame: ScreenRect(x: 2196, y: 1410, width: 38, height: 30), display: main)

    @Test(
        "with the icon hidden, the bar's right end is 8 pt from the right end of the display under the pointer (R5.f)")
    func iconHidden() throws {
        let anchor = try #require(
            BarAnchor.forShortcut(
                icon: Self.icon, iconShown: false, pointer: ScreenPoint(x: 900, y: 700),
                displays: [Self.main, Self.side]))
        #expect(anchor.display == Self.main)
        #expect(anchor.frame.maxX == 2552)
        #expect(anchor.frame.minY == 1440)
    }

    @Test("with the icon shown on the display under the pointer, the bar opens under the icon")
    func underIcon() {
        let anchor = BarAnchor.forShortcut(
            icon: Self.icon, iconShown: true, pointer: ScreenPoint(x: 900, y: 1439), displays: [Self.main, Self.side])
        #expect(anchor == Self.icon)
    }

    @Test("with the icon on another display, the bar opens at the right end of the pointer's display", .tags(.negative))
    func otherDisplay() throws {
        let anchor = try #require(
            BarAnchor.forShortcut(
                icon: Self.icon, iconShown: true, pointer: ScreenPoint(x: 3000, y: 500),
                displays: [Self.main, Self.side]))
        #expect(anchor.display == Self.side)
        #expect(anchor.frame.maxX == 4064)
        #expect(anchor.frame.minY == 982)
    }

    @Test("Quick Search's display is the one under the pointer, or the main display when none holds it (R1)")
    func displayUnderPointer() {
        let displays = [Self.main, Self.side]
        #expect(BarAnchor.display(under: ScreenPoint(x: 3000, y: 500), in: displays) == Self.side)
        #expect(BarAnchor.display(under: ScreenPoint(x: 900, y: 1440), in: displays) == Self.main)
        #expect(BarAnchor.display(under: ScreenPoint(x: 9000, y: -50), in: displays) == Self.main)
    }

    @Test("R4.g: a click with the pointer on display 2's menu bar opens there, as far from its right edge as the icon")
    func clickOnTheOtherDisplay() throws {
        let anchor = try #require(
            BarAnchor.forClick(
                item: BarFixture.anchorA, pointer: ScreenPoint(x: 3500, y: 1060),
                displays: [BarFixture.mainA, BarFixture.builtInB]))
        #expect(anchor.display == BarFixture.builtInB)
        #expect(anchor.frame.maxX == 3532)
        #expect(anchor.frame.maxY == 1077)
        #expect(anchor.frame.width == 40)
    }

    @Test("a click with the pointer on the icon's own display, or on no menu bar, opens under the icon's window")
    func clickOnTheIconsDisplay() throws {
        let same = try #require(
            BarAnchor.forClick(
                item: BarFixture.anchorA, pointer: ScreenPoint(x: 2000, y: 1430),
                displays: [BarFixture.mainA, BarFixture.builtInB]))
        #expect(same == BarFixture.anchorA)
        let nowhere = BarAnchor.forClick(
            item: BarFixture.anchorA, pointer: ScreenPoint(x: 3500, y: 500),
            displays: [BarFixture.mainA, BarFixture.builtInB])
        #expect(nowhere == BarFixture.anchorA)
        #expect(
            BarAnchor.forClick(item: nil, pointer: ScreenPoint(x: 3500, y: 1060), displays: [BarFixture.mainA]) == nil)
    }

    @Test("without a display there is no anchor", .tags(.negative))
    func noDisplay() {
        #expect(
            BarAnchor.forShortcut(icon: nil, iconShown: true, pointer: ScreenPoint(x: 0, y: 0), displays: []) == nil)
    }
}
