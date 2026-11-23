import CoreGraphics
import Foundation
import ImageIO
import NookBarCore
import Synchronization
import Testing

@testable import NookBarPlatform

/// Pictures of items cut from a capture of the menu bar (BAR-02, R2), with a pretend macOS: no test captures the screen.
@Suite("Menu bar pictures")
struct MenuBarPicturesTests {
    /// A pretend capture: a 2× picture of `rect`, or nothing; it counts its calls.
    final class Fake: @unchecked Sendable {
        var granted = true
        var fails = false
        let captures = Mutex<[CGRect]>([])

        var system: MenuBarPictures.System {
            MenuBarPictures.System(
                granted: { self.granted },
                capture: { rect in
                    self.captures.withLock { $0.append(rect) }
                    guard !self.fails else { return nil }
                    return MenuBarPicturesTests.image(width: Int(rect.width * 2), height: Int(rect.height * 2))
                })
        }
    }

    static func image(width: Int, height: Int) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }

    private let bar = ScreenRect(x: 0, y: 0, width: 2560, height: 30)
    private let key = unwrapped(ItemKey(text: "com.example.a"))

    @Test("a 22 × 24 pt item on a 2× display gives a 44 × 48 px PNG, from one capture of the menu bar (R2.a)")
    func picture() async throws {
        let fake = Fake()
        let pictures = await MenuBarPictures(system: fake.system).capture(
            [key: ScreenRect(x: 1000, y: 4, width: 22, height: 24)], menuBar: bar)
        let picture = try #require(pictures[key])
        #expect(picture.pixelWidth == 44)
        #expect(picture.pixelHeight == 48)
        let source = try #require(CGImageSourceCreateWithData(picture.png as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(decoded.width == 44 && decoded.height == 48)
        #expect(fake.captures.withLock { $0 } == [CGRect(x: 0, y: 0, width: 2560, height: 30)])
    }

    @Test("without Screen Recording nothing is captured and there is no picture (R2.b)", .tags(.negative))
    func notGranted() async {
        let fake = Fake()
        fake.granted = false
        let pictures = await MenuBarPictures(system: fake.system).capture(
            [key: ScreenRect(x: 1000, y: 4, width: 22, height: 24)], menuBar: bar)
        #expect(pictures.isEmpty)
        #expect(fake.captures.withLock { $0 }.isEmpty)
    }

    @Test("a capture that fails gives no picture, and no item asks for no capture (R2.c)", .tags(.negative))
    func failsOrNothingToCapture() async {
        let fake = Fake()
        fake.fails = true
        #expect(
            await MenuBarPictures(system: fake.system).capture(
                [key: ScreenRect(x: 1000, y: 4, width: 22, height: 24)], menuBar: bar
            ).isEmpty)
        let idle = Fake()
        #expect(await MenuBarPictures(system: idle.system).capture([:], menuBar: bar).isEmpty)
        #expect(idle.captures.withLock { $0 }.isEmpty)
    }

    static func transparentBarImage(width: Int, height: Int, glyphFrame: CGRect, whiteGlyph: Bool) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context?.setFillColor(
            whiteGlyph
                ? CGColor(red: 1, green: 1, blue: 1, alpha: 1) : CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
        context?.fill(glyphFrame)
        return context?.makeImage()
    }

    @Test("transparent Menubar capture skips fallback, captures system slots and records polarity (SPEC-001 R2.a)")
    func transparentWindowAndSystemItems() async throws {
        let windowCalls = Mutex(0)
        let fallbackCalls = Mutex(0)
        let system = MenuBarPictures.System(
            granted: { true },
            captureWindow: { rect in
                windowCalls.withLock { $0 += 1 }
                guard
                    let image = Self.transparentBarImage(
                        width: Int(rect.width * 2), height: Int(rect.height * 2),
                        glyphFrame: CGRect(x: 2020, y: 12, width: 120, height: 32), whiteGlyph: true)
                else { return nil }
                return MenuBarPictures.CapturedBar(image: image, pointScale: 2, hasTransparentBackground: true)
            },
            captureFallback: { _ in
                fallbackCalls.withLock { $0 += 1 }
                return nil
            })
        let clockKey = 9
        let wideFrame = ScreenRect(x: 1000, y: 4, width: 80, height: 24)
        let clockFrame = ScreenRect(x: 1090, y: 4, width: 90, height: 24)
        let result = await MenuBarPictures(system: system).capture(
            PictureCaptureRequest(items: [key: wideFrame], system: [clockKey: clockFrame], menuBar: bar))
        #expect(windowCalls.withLock { $0 } == 1)
        #expect(fallbackCalls.withLock { $0 } == 0)
        let item = try #require(result.items[key])
        // Trims horizontal transparent margins around the 120 px glyph (+2 px padding each side = 124 px, 62 pt).
        #expect(item.pixelWidth == 124 && item.pixelHeight == 48)
        #expect(item.pointWidth == 62)
        #expect(item.hasTransparentBackground)
        #expect(item.glyphsAreLight == true)
        let clock = try #require(result.system[clockKey])
        #expect(clock.pixelWidth == 180 && clock.pixelHeight == 48)
        #expect(clock.pointWidth == 90)
        #expect(clock.hasTransparentBackground)
    }

    @Test("solid backdrop from Menubar window falls back cleanly without failing (SPEC-001 R2.b)", .tags(.negative))
    func solidBackdropFallsBack() async throws {
        let windowCalls = Mutex(0)
        let fallbackCalls = Mutex(0)
        let system = MenuBarPictures.System(
            granted: { true },
            captureWindow: { rect in
                windowCalls.withLock { $0 += 1 }
                guard let solid = Self.image(width: Int(rect.width * 2), height: Int(rect.height * 2)) else {
                    return nil
                }
                return MenuBarPictures.CapturedBar(image: solid, pointScale: 2, hasTransparentBackground: true)
            },
            captureFallback: { rect in
                fallbackCalls.withLock { $0 += 1 }
                guard let image = Self.image(width: Int(rect.width * 2), height: Int(rect.height * 2)) else {
                    return nil
                }
                return MenuBarPictures.CapturedBar(image: image, pointScale: 2, hasTransparentBackground: false)
            })
        let result = await MenuBarPictures(system: system).capture(
            PictureCaptureRequest(
                items: [key: ScreenRect(x: 1000, y: 4, width: 22, height: 24)],
                system: [0: ScreenRect(x: 1040, y: 4, width: 26, height: 24)],
                menuBar: bar))
        #expect(windowCalls.withLock { $0 } == 1)
        #expect(fallbackCalls.withLock { $0 } == 1)
        let pic = try #require(result.items[key])
        #expect(!pic.hasTransparentBackground)
        #expect(pic.glyphsAreLight == nil)
        #expect(pic.pointWidth == 22)
        #expect(result.system[0]?.pixelWidth == 52)
    }

    @Test(
        "tall 33 pt transparent Menubar capture trims excess outer margin to one shared baseline band (SPEC-003 R1.a, R1.b)",
        .tags(.negative))
    func tallTransparentBarSharedVerticalTrimAndBlankFallback() async throws {
        let tallBar = ScreenRect(x: 0, y: 0, width: 1512, height: 33)
        let secondKey = try #require(ItemKey(text: "com.example.b"))
        let blankKey = try #require(ItemKey(text: "com.example.blank"))
        let clockKey = 2
        let tallSystem = MenuBarPictures.System(
            granted: { true },
            captureWindow: { rect in
                let pxW = Int(rect.width * 2)
                let pxH = Int(rect.height * 2)  // 66 px on 33 pt notched bar
                let context = CGContext(
                    data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.clear(CGRect(x: 0, y: 0, width: pxW, height: pxH))
                context?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                // Item 1: short glyph rows 24..<40; Item 2: taller glyph rows 17..<49 (32 px ink centered at 33).
                context?.fill(CGRect(x: 1610, y: 24, width: 32, height: 16))
                context?.fill(CGRect(x: 1706, y: 17, width: 100, height: 32))
                // System clock: rows 19..<47.
                context?.fill(CGRect(x: 1910, y: 19, width: 140, height: 28))
                guard let image = context?.makeImage() else { return nil }
                return MenuBarPictures.CapturedBar(image: image, pointScale: 2, hasTransparentBackground: true)
            },
            captureFallback: { _ in nil })

        let result = await MenuBarPictures(system: tallSystem).capture(
            PictureCaptureRequest(
                items: [
                    key: ScreenRect(x: 800, y: 0, width: 26, height: 33),
                    secondKey: ScreenRect(x: 848, y: 0, width: 60, height: 33),
                    blankKey: ScreenRect(x: 920, y: 0, width: 22, height: 33),
                ],
                system: [clockKey: ScreenRect(x: 950, y: 0, width: 80, height: 33)],
                menuBar: tallBar))

        let first = try #require(result.items[key])
        let second = try #require(result.items[secondKey])
        let blank = try #require(result.items[blankKey])
        let clock = try #require(result.system[clockKey])
        // Shared vertical band crops all items uniformly to 48 px (24 pt @ 2x) preserving horizontal baseline alignment.
        #expect(first.pixelHeight == 48)
        #expect(second.pixelHeight == 48)
        #expect(blank.pixelHeight == 48)
        #expect(clock.pixelHeight == 48)
        #expect(first.pointScale == 2)
        #expect(clock.pointScale == 2)

        // Asymmetric ink near visual top (CGContext y = 44..56 inside 66 px height -> image rows 10..22) must NOT clip ink.
        let topSkewedSystem = MenuBarPictures.System(
            granted: { true },
            captureWindow: { rect in
                let pxW = Int(rect.width * 2)
                let pxH = Int(rect.height * 2)
                let context = CGContext(
                    data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.clear(CGRect(x: 0, y: 0, width: pxW, height: pxH))
                context?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                context?.fill(CGRect(x: 1610, y: 46, width: 30, height: 14))
                guard let image = context?.makeImage() else { return nil }
                return MenuBarPictures.CapturedBar(image: image, pointScale: 2, hasTransparentBackground: true)
            },
            captureFallback: { _ in nil })
        let topSkewResult = await MenuBarPictures(system: topSkewedSystem).capture(
            PictureCaptureRequest(items: [key: ScreenRect(x: 800, y: 0, width: 26, height: 33)], menuBar: tallBar))
        let topPic = try #require(topSkewResult.items[key])
        #expect(topPic.pixelHeight == 48)
        #expect(topPic.glyphsAreLight == true)

        // All-blank frames keep original 66 px height without failing (R1.b).
        let blankOnlySystem = MenuBarPictures.System(
            granted: { true },
            captureWindow: { rect in
                let pxW = Int(rect.width * 2)
                let pxH = Int(rect.height * 2)
                let context = CGContext(
                    data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.clear(CGRect(x: 0, y: 0, width: pxW, height: pxH))
                // Foreground ink exists outside the requested item frames, while requested crops are blank.
                context?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                context?.fill(CGRect(x: 100, y: 20, width: 24, height: 24))
                guard let image = context?.makeImage() else { return nil }
                return MenuBarPictures.CapturedBar(image: image, pointScale: 2, hasTransparentBackground: true)
            },
            captureFallback: { _ in nil })
        let blankResult = await MenuBarPictures(system: blankOnlySystem).capture(
            PictureCaptureRequest(items: [blankKey: ScreenRect(x: 920, y: 0, width: 22, height: 33)], menuBar: tallBar))
        #expect(try #require(blankResult.items[blankKey]).pixelHeight == 66)
    }

    @Test(
        "DisplayScale reads hardware mode pixels over points instead of macOS 26/27 SCDisplay 1x point width (SPEC-004 R1)"
    )
    func displayScaleHardwareMode() {
        #expect(
            DisplayScale.pixelScale(modePixelWidth: 5120, modePointWidth: 2560, scWidth: 2560, frameWidth: 2560) == 2)
        #expect(
            DisplayScale.pixelScale(modePixelWidth: 3024, modePointWidth: 1512, scWidth: 1512, frameWidth: 1512) == 2)
        #expect(
            DisplayScale.pixelScale(modePixelWidth: 1920, modePointWidth: 1920, scWidth: 1920, frameWidth: 1920) == 1)
        #expect(DisplayScale.pixelScale(modePixelWidth: 0, modePointWidth: 0, scWidth: 0, frameWidth: 0) == 2)
    }

    @Test(
        "saturated colored icons stay transparent without contrasting white box while dark monochrome keeps false (SPEC-004 R2)"
    )
    func glyphsAreLightChromaAwareness() async throws {
        func transparentGlyphBar(red: Double, green: Double, blue: Double) throws -> CGImage {
            let pxW = Int(bar.width * 2)
            let pxH = Int(bar.height * 2)
            let context = try #require(
                CGContext(
                    data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.clear(CGRect(x: 0, y: 0, width: pxW, height: pxH))
            context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
            context.fill(CGRect(x: 2012, y: 14, width: 28, height: 28))
            return try #require(context.makeImage())
        }

        // Vivid red icon (`avgLuminance ~0.27..0.43`, `avgChroma ~0.75`): visible on dark indigo, must NOT get a white pill.
        let redBar = try transparentGlyphBar(red: 0.95, green: 0.20, blue: 0.20)
        let redSystem = MenuBarPictures.System(
            granted: { true },
            captureWindow: { _ in
                MenuBarPictures.CapturedBar(image: redBar, pointScale: 2, hasTransparentBackground: true)
            },
            captureFallback: { _ in nil })
        let redResult = await MenuBarPictures(system: redSystem).capture(
            PictureCaptureRequest(items: [key: ScreenRect(x: 1000, y: 0, width: 28, height: 30)], menuBar: bar))
        let redPic = try #require(redResult.items[key])
        #expect(redPic.glyphsAreLight == nil)
        #expect(!redPic.needsContrastingBacking(darkAppearance: true))
        #expect(!redPic.needsContrastingBacking(darkAppearance: false))

        // Monochrome black & monochrome white still classify dark/light accurately.
        let blackBar = try transparentGlyphBar(red: 0.04, green: 0.04, blue: 0.04)
        #expect(MenuBarPictures.glyphsAreLight(in: blackBar, hasTransparentBackground: true) == false)

        let whiteBar = try transparentGlyphBar(red: 1.0, green: 1.0, blue: 1.0)
        #expect(MenuBarPictures.glyphsAreLight(in: whiteBar, hasTransparentBackground: true) == true)
    }
}
