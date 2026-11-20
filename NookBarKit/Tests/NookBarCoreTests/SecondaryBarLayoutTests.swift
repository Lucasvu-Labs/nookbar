import Foundation
import NookBarCore
import Testing

@Suite("Secondary bar layout")
struct SecondaryBarLayoutTests {
    @Test("a member's cell is its item's width within 16 to 220 pt, and 24 pt when unknown (SPEC-006 R1)")
    func cellWidths() {
        #expect(SecondaryBarLayout.widest == 220)
        #expect(SecondaryBarLayout.rowHeight == 26)
        #expect(SecondaryBarLayout.cellWidth(22) == 22)
        #expect(SecondaryBarLayout.cellWidth(nil) == 24)
        #expect(SecondaryBarLayout.cellWidth(4) == 16)
        #expect(SecondaryBarLayout.cellWidth(180) == 180)
        #expect(SecondaryBarLayout.cellWidth(300) == 220)
    }

    @Test("a width that is not a number takes the unknown width", .tags(.negative))
    func cellWidthNotANumber() {
        #expect(SecondaryBarLayout.cellWidth(.nan) == 24)
        #expect(SecondaryBarLayout.cellWidth(.infinity) == 24)
    }

    @Test(
        "R5.b of SPEC-FURL-2026-11-20-003: three members fit in one row, 4 pt apart with 8 pt of padding, and do not scroll",
        .tags(.negative))
    func oneRow() {
        let widths = [22.0, 30, 24]
        let row = SecondaryBarLayout.row(widths, maximumWidth: 1496)
        #expect(row.content == 84)
        #expect(row.visible == 84)
        let size = SecondaryBarLayout.size(widths, maximumWidth: 1496)
        #expect(size.width == 100)
        #expect(size.height == 42)
    }

    @Test(
        "R5.a of SPEC-FURL-2026-11-20-003: 60 members of 22 pt on a 1512 pt display make one 1556 pt row in a 1496 pt bar"
    )
    func sixtyMembersScroll() {
        let widths = Array(repeating: 22.0, count: 60)
        let row = SecondaryBarLayout.row(widths, maximumWidth: 1512 - 16)
        #expect(row.content == 1556)
        #expect(row.visible == 1480)
        let size = SecondaryBarLayout.size(widths, maximumWidth: 1496)
        #expect(size.width == 1496)
        #expect(size.height == 42)
    }

    @Test("a cell wider than the room scrolls in the one row", .tags(.negative))
    func cellWiderThanTheRoom() {
        let row = SecondaryBarLayout.row([64, 64], maximumWidth: 60)
        #expect(row.content == 132)
        #expect(row.visible == 44)
        let size = SecondaryBarLayout.size([64, 64], maximumWidth: 60)
        #expect(size.width == 60)
        #expect(size.height == 42)
    }

    @Test("no member makes an empty row")
    func noMembers() {
        let row = SecondaryBarLayout.row([], maximumWidth: 1496)
        #expect(row.content == 0)
        #expect(row.visible == 0)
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

@Suite("Menu bar windows filter")
struct MenuBarWindowsFilterTests {
    private let main = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
    private let secondary = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 949))

    @Test("another PID's popover directly below a display's menu bar opens the watch (SPEC-005 R7.a)")
    func popoverBelowMenuBar() {
        let displays = [main, secondary]
        let mainPopover = WindowSnapshot(
            ownerPID: 420, layer: 25, alpha: 1, bounds: ScreenRect(x: 1900, y: 30, width: 260, height: 320))
        #expect(
            MenuBarWindowsFilter.isOpenMenu(
                [mainPopover], ownPID: 777, displays: displays, normalLevel: 0, popUpLevel: 101))

        // Secondary display top in Quartz is 1440 - 1077 = 363; bar bottom is 363 + 33 = 396.
        let secondaryPopover = WindowSnapshot(
            ownerPID: 420, layer: 3, alpha: 1, bounds: ScreenRect(x: 3400, y: 396, width: 280, height: 240))
        #expect(
            MenuBarWindowsFilter.isOpenMenu(
                [secondaryPopover], ownPID: 777, displays: displays, normalLevel: 0, popUpLevel: 101))
    }

    @Test(
        "NookBar's own panels and normal or distant windows never trigger isOpenMenu (SPEC-005 R7.b)", .tags(.negative))
    func ignoresOwnPanelsAndNormalWindows() {
        let displays = [main, secondary]
        let ownPanel = WindowSnapshot(
            ownerPID: 777, layer: 25, alpha: 1, bounds: ScreenRect(x: 1800, y: 36, width: 320, height: 48))
        let ownPopUp = WindowSnapshot(
            ownerPID: 777, layer: 101, alpha: 1, bounds: ScreenRect(x: 1800, y: 36, width: 200, height: 120))
        let normalWindowAtTop = WindowSnapshot(
            ownerPID: 420, layer: 0, alpha: 1, bounds: ScreenRect(x: 400, y: 30, width: 900, height: 700))
        let invisiblePopover = WindowSnapshot(
            ownerPID: 420, layer: 25, alpha: 0, bounds: ScreenRect(x: 1800, y: 30, width: 240, height: 200))
        let tallFloatingPanel = WindowSnapshot(
            ownerPID: 420, layer: 20, alpha: 1, bounds: ScreenRect(x: 0, y: 30, width: 80, height: 1380))
        let detachedPopover = WindowSnapshot(
            ownerPID: 420, layer: 25, alpha: 1, bounds: ScreenRect(x: 900, y: 200, width: 300, height: 220))
        let serverBar = WindowSnapshot(
            ownerPID: 88, layer: 24, alpha: 1, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30))

        #expect(
            !MenuBarWindowsFilter.isOpenMenu(
                [
                    ownPanel, ownPopUp, normalWindowAtTop, invisiblePopover, tallFloatingPanel, detachedPopover,
                    serverBar,
                ],
                ownPID: 777, displays: displays, normalLevel: 0, popUpLevel: 101))
    }
}

@Suite("Item picture contrast")
struct ItemPictureContrastTests {
    @Test(
        "transparent light glyphs need backing in Light Mode and dark glyphs need backing in Dark Mode (SPEC-001 R3.b)")
    func transparentPolarity() {
        let light = ItemPicture(
            png: Data(), pixelWidth: 44, pixelHeight: 48, pointWidth: 22, hasTransparentBackground: true,
            glyphsAreLight: true)
        #expect(light.needsContrastingBacking(darkAppearance: false))
        #expect(!light.needsContrastingBacking(darkAppearance: true))

        let dark = ItemPicture(
            png: Data(), pixelWidth: 44, pixelHeight: 48, pointWidth: 22, hasTransparentBackground: true,
            glyphsAreLight: false)
        #expect(dark.needsContrastingBacking(darkAppearance: true))
        #expect(!dark.needsContrastingBacking(darkAppearance: false))
    }

    @Test("opaque composite captures and unknown glyph polarity need no extra backing", .tags(.negative))
    func opaqueOrUnknown() {
        let opaque = ItemPicture(
            png: Data(), pixelWidth: 44, pixelHeight: 48, pointWidth: 22, hasTransparentBackground: false,
            glyphsAreLight: true)
        #expect(!opaque.needsContrastingBacking(darkAppearance: false))
        #expect(!opaque.needsContrastingBacking(darkAppearance: true))

        let unknown = ItemPicture(
            png: Data(), pixelWidth: 44, pixelHeight: 48, pointWidth: 22, hasTransparentBackground: true,
            glyphsAreLight: nil)
        #expect(!unknown.needsContrastingBacking(darkAppearance: false))
        #expect(!unknown.needsContrastingBacking(darkAppearance: true))
    }
}
