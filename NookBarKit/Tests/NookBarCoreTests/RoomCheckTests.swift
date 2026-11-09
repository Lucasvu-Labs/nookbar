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
}
