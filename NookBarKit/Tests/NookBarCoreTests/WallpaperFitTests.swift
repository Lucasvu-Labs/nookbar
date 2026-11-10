import NookBarCore
import Testing

@Suite("Wallpaper fit")
struct WallpaperFitTests {
    @Test("R11.a: a 4000 × 3000 px picture filling a 1512 × 982 pt display: the 32 pt bar shows rows 201 to 286")
    func fillWithClipping() {
        let strip = WallpaperFit.strip(
            imageWidth: 4000, imageHeight: 3000, displayWidth: 1512, displayHeight: 982, barHeight: 32,
            placement: .fill)
        #expect(strip == ScreenRect(x: 0, y: 201, width: 4000, height: 85))
    }

    @Test("a picture wider than its display is cut at both sides")
    func fillCutsTheSides() {
        // 3000 × 1000 px on 1512 × 982 pt: scale 0.982, 2946 pt wide, 717 pt cut on each side.
        let strip = WallpaperFit.strip(
            imageWidth: 3000, imageHeight: 1000, displayWidth: 1512, displayHeight: 982, barHeight: 32,
            placement: .fill)
        #expect(strip == ScreenRect(x: 730, y: 0, width: 1540, height: 33))
    }

    @Test("a stretched picture shows its top rows in proportion")
    func stretch() {
        let strip = WallpaperFit.strip(
            imageWidth: 4000, imageHeight: 3000, displayWidth: 1512, displayHeight: 982, barHeight: 32,
            placement: .stretch)
        #expect(strip == ScreenRect(x: 0, y: 0, width: 4000, height: 98))
    }

    @Test("a placement the sampler does not read, or sizes that are not positive, give nothing", .tags(.negative))
    func notRead() {
        #expect(
            WallpaperFit.strip(
                imageWidth: 4000, imageHeight: 3000, displayWidth: 1512, displayHeight: 982, barHeight: 32,
                placement: .other) == nil)
        #expect(
            WallpaperFit.strip(
                imageWidth: 0, imageHeight: 3000, displayWidth: 1512, displayHeight: 982, barHeight: 32,
                placement: .fill) == nil)
        #expect(
            WallpaperFit.strip(
                imageWidth: 4000, imageHeight: .nan, displayWidth: 1512, displayHeight: 982, barHeight: 32,
                placement: .fill) == nil)
    }
}
