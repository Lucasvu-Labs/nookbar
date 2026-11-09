import CoreGraphics
import Foundation
import ImageIO
import NookBarCore
import NookBarPlatform
import Synchronization
import Testing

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
    private let key = ItemKey(text: "com.example.a")!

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
}
