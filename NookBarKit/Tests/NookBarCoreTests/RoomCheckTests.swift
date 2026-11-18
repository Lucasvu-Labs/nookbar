import NookBarCore
import Testing

@Suite("Room check")
struct RoomCheckTests {
    private typealias Fixture = SecondaryBarFixture

    @Test("the leftmost item a click would show: Hidden's first item, system items included")
    func leftmostHidden() {
        let reading = Fixture.reading()
        #expect(RoomCheck.leftmostX(of: [.hidden], in: reading) == 650)
        #expect(RoomCheck.leftmostX(of: [.alwaysHidden, .hidden], in: reading) == 600)
        #expect(RoomCheck.leftmostX(of: [.alwaysHidden], in: reading) == 600)
    }

    @Test("zones with no item, or a reading without dividers, have no leftmost item", .tags(.negative))
    func noLeftmost() {
        let emptyHidden = Fixture.reading(
            Fixture.items.filter { !([650, 690, 720, 750] as [Double]).contains($0.reading.frame.minX) })
        #expect(RoomCheck.leftmostX(of: [.hidden], in: emptyHidden) == nil)
        let noDividers = Fixture.reading(Fixture.items.filter { $0.reading.identifier == nil })
        #expect(RoomCheck.leftmostX(of: [.hidden], in: noDividers) == nil)
    }

    @Test("app menus ending at x 700 leave no room for Hidden starting at x 650 (R8.a)")
    func noRoom() {
        #expect(!RoomCheck.fits(leftmostX: 650, menusEnd: 700))
        #expect(!RoomCheck.fits(leftmostX: 707.5, menusEnd: 700))
    }

    @Test("Hidden starting at x 900 fits right of menus ending at x 700 (R8.b)", .tags(.negative))
    func room() {
        #expect(RoomCheck.fits(leftmostX: 900, menusEnd: 700))
        #expect(RoomCheck.fits(leftmostX: 708, menusEnd: 700))
    }

    @Test("an item left of the notch's right edge has no room, whatever the menus")
    func notch() {
        #expect(!RoomCheck.fits(leftmostX: 3300, menusEnd: 3000, notch: 3223.5...3408.5))
        #expect(RoomCheck.fits(leftmostX: 3420, menusEnd: 3000, notch: 3223.5...3408.5))
    }

    @Test("auto-collapse keeps Hidden shown on a 3440 pt main display where it fits (R9.a)")
    func wideDisplayKeepsHidden() {
        #expect(RoomCheck.keepsHiddenShown(mainDisplayWidth: 3440, hiddenFits: true))
    }

    @Test("a 2560 pt main display, or items that do not fit, collapse as before (R9.b)", .tags(.negative))
    func notWideEnough() {
        #expect(!RoomCheck.keepsHiddenShown(mainDisplayWidth: 2560, hiddenFits: true))
        #expect(!RoomCheck.keepsHiddenShown(mainDisplayWidth: 3440, hiddenFits: false))
    }

    @Test(
        "multi-display room check projects leftmost item from right edge and menusEnd from left edge onto target display's notch (SPEC-006 R4)"
    )
    func multiDisplayProjection() {
        let external = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        let notchedBuiltIn = DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950),
            safeAreaTop: 32,
            auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 1045, width: 663.5, height: 32),
            auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 1045, width: 663.5, height: 32))
        let reading = Fixture.reading([
            Fixture.control(.alwaysHiddenDivider, x: 1650),
            Fixture.control(.alwaysHiddenExtension, x: 1660),
            Fixture.item("com.example.h1", x: 1750, width: 30, app: "H1"),
            Fixture.control(.hiddenDivider, x: 1850),
            Fixture.control(.hiddenExtension, x: 1860),
            Fixture.control(.icon, x: 1880),
        ])
        // Hidden item sits at 1750 on 2560 pt external (810 pt from right edge). With menusEnd = 600:
        // On non-notched external, 1750 >= 608 fits; projected onto built-in (4072 - 810 = 3262), 3262 >= 3160 + 8
        // yet lands inside built-in notch (3223.5...3408.5) so it does not fit (R4.a).
        let displays = [external, notchedBuiltIn]
        #expect(RoomCheck.fits(zones: [.hidden], in: reading, menusEnd: 600, on: external, displays: displays) == true)
        #expect(
            RoomCheck.fits(zones: [.hidden], in: reading, menusEnd: 600, on: notchedBuiltIn, displays: displays)
                == false)

        // With menusEnd extending further right (`2560 + 860 = 3420`) and item far right (`x = 2400 -> 3912`), fits.
        let wideItems = Fixture.reading([
            Fixture.control(.alwaysHiddenDivider, x: 2300),
            Fixture.control(.alwaysHiddenExtension, x: 2310),
            Fixture.item("com.example.h1", x: 2400, width: 30, app: "H1"),
            Fixture.control(.hiddenDivider, x: 2450),
            Fixture.control(.hiddenExtension, x: 2460),
            Fixture.control(.icon, x: 2480),
        ])
        #expect(
            RoomCheck.fits(zones: [.hidden], in: wideItems, menusEnd: 600, on: notchedBuiltIn, displays: displays)
                == true)
    }
}
