import AppKit
import Foundation
import Testing

/// The brand's pictures carry the Cobalt brand, with no royal indigo or purple left (R1.b of
/// SPEC-NOOKBAR-2026-11-26-001, ADR-FURL-2026-11-26-001, r2-c1-spec-conformance-10).
@Suite("Brand icon")
struct BrandIconTests {
    /// The share of a picture's clearly coloured pixels, on a 64 by 64 sample, whose hue is indigo or purple (225° to
    /// 330°); near-grey, dark or see-through pixels do not count.
    static func purpleShare(_ image: CGImage) -> Double {
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return 1 }
        var coloured = 0
        var purple = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.5 else { continue }
            let red = Double(pixels[index]) / 255 / alpha
            let green = Double(pixels[index + 1]) / 255 / alpha
            let blue = Double(pixels[index + 2]) / 255 / alpha
            let high = max(red, green, blue)
            let low = min(red, green, blue)
            guard high > 0.2, (high - low) / high > 0.35 else { continue }
            coloured += 1
            let delta = high - low
            var hue: Double
            if high == red {
                hue = 60 * ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
            } else if high == green {
                hue = 60 * ((blue - red) / delta + 2)
            } else {
                hue = 60 * ((red - green) / delta + 4)
            }
            if hue < 0 { hue += 360 }
            if (225...330).contains(hue) { purple += 1 }
        }
        return coloured == 0 ? 0 : Double(purple) / Double(coloured)
    }

    private static func filled(red: Double, green: Double, blue: Double) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return try #require(context.makeImage())
    }

    @Test("the check tells the old royal indigo from Cobalt")
    func checkTellsIndigoFromCobalt() throws {
        // #5550EF, the accent before 2026-11-26, and #0071E3, the Cobalt accent.
        #expect(Self.purpleShare(try Self.filled(red: 0x55 / 255, green: 0x50 / 255, blue: 0xEF / 255)) == 1)
        #expect(Self.purpleShare(try Self.filled(red: 0, green: 0x71 / 255, blue: 0xE3 / 255)) == 0)
    }

    @Test("the app icon's ten PNGs and the 1024 pt brand icon hold no indigo or purple", .tags(.negative))
    func iconsHoldNoPurple() throws {
        let root = StringCatalogTests.repository
        let folder = root.appending(path: "NookBar/Assets.xcassets/AppIcon.appiconset")
        let icons = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "png" }
        #expect(icons.count == 10)
        for url in icons + [root.appending(path: "docs/brand/nookbar-icon-1024.png")] {
            let image = try #require(NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let share = Self.purpleShare(image)
            #expect(share < 0.02, "\(url.lastPathComponent): \(share)")
        }
    }
}
