import NookBarCore
import Testing

@Suite("Secondary bar layout")
struct SecondaryBarLayoutTests {
    @Test("a member's cell is its item's width within 16 to 64 pt, and 24 pt when unknown")
    func cellWidths() {
        #expect(SecondaryBarLayout.cellWidth(22) == 22)
        #expect(SecondaryBarLayout.cellWidth(nil) == 24)
        #expect(SecondaryBarLayout.cellWidth(4) == 16)
        #expect(SecondaryBarLayout.cellWidth(300) == 64)
    }

    @Test("a width that is not a number takes the unknown width", .tags(.negative))
    func cellWidthNotANumber() {
        #expect(SecondaryBarLayout.cellWidth(.nan) == 24)
        #expect(SecondaryBarLayout.cellWidth(.infinity) == 24)
    }

    @Test("three members fit in one row: their widths 4 pt apart, with 8 pt of padding around")
    func oneRow() {
        let widths = [22.0, 30, 24]
        #expect(SecondaryBarLayout.rows(widths, maximumWidth: 1496) == [[0, 1, 2]])
        let size = SecondaryBarLayout.size(widths, maximumWidth: 1496)
        #expect(size.width == 100)
        #expect(size.height == 40)
    }

    @Test("60 members of 22 pt on a 1512 pt display wrap into rows of at most 1496 pt (R1.c)", .tags(.negative))
    func sixtyMembersWrap() {
        let widths = Array(repeating: 22.0, count: 60)
        let rows = SecondaryBarLayout.rows(widths, maximumWidth: 1512 - 16)
        #expect(rows.count == 2)
        #expect(rows.first?.count == 57)
        #expect(rows.flatMap { $0 } == Array(0..<60))
        let size = SecondaryBarLayout.size(widths, maximumWidth: 1496)
        #expect(size.width == 1494)
        #expect(size.height == 68)
    }

    @Test("a cell wider than the room still gets a row of its own", .tags(.negative))
    func cellWiderThanTheRoom() {
        #expect(SecondaryBarLayout.rows([64, 64], maximumWidth: 60) == [[0], [1]])
    }

    @Test("no member makes no row")
    func noMembers() {
        #expect(SecondaryBarLayout.rows([], maximumWidth: 1496).isEmpty)
    }
}

@Suite("Picture crop")
struct PictureCropTests {
    private let bar = ScreenRect(x: 0, y: 0, width: 2560, height: 30)

    @Test("a 22 × 24 pt item on a 2× display is a 44 × 48 px picture (R2.a)")
    func pixelScale() {
        let crop = PixelRect.crop(ScreenRect(x: 1000, y: 4, width: 22, height: 24), in: bar, scale: 2)
        #expect(crop == PixelRect(x: 2000, y: 8, width: 44, height: 48))
    }

    @Test("a frame between pixels rounds outwards")
    func roundsOutwards() {
        let crop = PixelRect.crop(ScreenRect(x: 10.25, y: 3.5, width: 21.5, height: 23), in: bar, scale: 2)
        #expect(crop == PixelRect(x: 20, y: 7, width: 44, height: 46))
    }

    @Test("an item outside the captured bar has no picture, and one across its edge only its part", .tags(.negative))
    func outsideTheBar() {
        #expect(PixelRect.crop(ScreenRect(x: 3000, y: 4, width: 22, height: 24), in: bar, scale: 2) == nil)
        #expect(PixelRect.crop(ScreenRect(x: 100, y: 4, width: 0, height: 24), in: bar, scale: 2) == nil)
        let edge = PixelRect.crop(ScreenRect(x: 2550, y: 4, width: 22, height: 24), in: bar, scale: 2)
        #expect(edge == PixelRect(x: 5100, y: 8, width: 20, height: 48))
    }
}
