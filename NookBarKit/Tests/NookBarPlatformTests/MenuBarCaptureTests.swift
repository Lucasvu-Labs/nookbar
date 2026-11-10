import CoreGraphics
import Foundation
import NookBarCore
import Testing

@testable import NookBarPlatform

/// Pictures of parts of the menu bar without NookBar's windows (RULE-08, STYLE-16; R2, R5 of slice 14), over a fake
/// capture: nothing here takes a real screenshot.
@Suite("Menu bar capture")
struct MenuBarCaptureTests {
    /// A picture `width` × `height` px whose left half is `left` and right half `right`, grey levels from 0 to 1.
    static func image(width: Int, height: Int, left: Double, right: Double) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(srgbRed: left, green: left, blue: left, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(srgbRed: right, green: right, blue: right, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()
    }

    /// The captures asked for, each answered with the same picture.
    final class Captures: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [(rect: ScreenRect, width: Int, height: Int)] = []
        let image: CGImage?

        init(_ image: CGImage?) {
            self.image = image
        }

        func take(_ rect: ScreenRect, _ width: Int, _ height: Int) -> CGImage? {
            lock.withLock { all.append((rect, width, height)) }
            return image
        }

        var requests: [(rect: ScreenRect, width: Int, height: Int)] {
            lock.withLock { all }
        }
    }

    @Test("R2.c, R5.b: without Screen Recording nothing is captured", .tags(.negative))
    func notGranted() async {
        let captures = Captures(Self.image(width: 16, height: 16, left: 0, right: 1))
        let capture = MenuBarCapture(granted: { false }, capture: { captures.take($0, $1, $2) })
        #expect(await capture.grays(of: ScreenRect(x: 2000, y: 0, width: 24, height: 30)) == nil)
        #expect(await capture.luminance(of: ScreenRect(x: 0, y: 0, width: 2560, height: 30)) == nil)
        #expect(captures.requests.isEmpty)
    }

    @Test("R2: an item's frame becomes 8 × 8 grey levels, row by row from the top left")
    func grays() async throws {
        let captures = Captures(Self.image(width: 16, height: 16, left: 0, right: 1))
        let capture = MenuBarCapture(granted: { true }, capture: { captures.take($0, $1, $2) })
        let frame = ScreenRect(x: 2000, y: 0, width: 24, height: 30)
        let levels = try #require(await capture.grays(of: frame))
        #expect(levels.count == 64)
        for row in 0..<8 {
            #expect(levels[(row * 8)..<(row * 8 + 4)].allSatisfy { $0 < 64 })
            #expect(levels[(row * 8 + 4)..<(row * 8 + 8)].allSatisfy { $0 > 191 })
        }
        #expect(captures.requests.map(\.rect) == [frame])
    }

    @Test("R5.a: a bar strip's mean luminance, from one small picture of it")
    func luminance() async throws {
        let strip = ScreenRect(x: 0, y: 0, width: 2560, height: 30)
        let white = MenuBarCapture(granted: { true }, capture: { Self.image(width: $1, height: $2, left: 1, right: 1) })
        #expect(try #require(await white.luminance(of: strip)) > 0.99)
        let half = Captures(Self.image(width: 64, height: 4, left: 0, right: 1))
        let capture = MenuBarCapture(granted: { true }, capture: { half.take($0, $1, $2) })
        let mean = try #require(await capture.luminance(of: strip))
        #expect(abs(mean - 0.5) < 0.01)
        #expect(half.requests.map(\.rect) == [strip])
        #expect(half.requests.map { [$0.width, $0.height] } == [[64, 4]])
    }

    @Test("R5.a: a capture leaves out exactly the windows of NookBar's own process")
    func ownWindowsLeftOut() {
        let windows: [(id: Int, pid: pid_t?)] = [(1, 501), (2, 77), (3, nil), (4, 501)]
        #expect(MenuBarCapture.ownWindows(windows, own: 501) { $0.pid }.map { $0.id } == [1, 4])
    }
}
