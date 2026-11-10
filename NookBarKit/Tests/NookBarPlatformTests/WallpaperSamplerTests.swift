import CoreGraphics
import Foundation
import ImageIO
import NookBarCore
import NookBarPlatform
import Testing
import UniformTypeIdentifiers

/// The wallpaper strip behind the menu bar, read from pictures this test writes in a folder of its own (R11 of slice
/// 11): never the owner's desktop picture.
@Suite("Wallpaper sampler")
struct WallpaperSamplerTests {
    /// The built-in display's size and bar, as slice 10 measured them.
    private let request = WallpaperRequest(display: nil, displayWidth: 1512, displayHeight: 982, barHeight: 32)

    /// A folder of its own under the temporary directory, removed by the caller.
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "nookbar-wallpaper-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A JPEG `width` × `height` px whose first `whiteRows` rows from the top are white and the rest black.
    private func picture(at url: URL, width: Int = 4000, height: Int = 3000, whiteRows: Int = 300) throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        // Core Graphics counts rows from the bottom: the top rows are the last ones.
        context.fill(CGRect(x: 0, y: height - whiteRows, width: width, height: whiteRows))
        let image = try #require(context.makeImage())
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    private func sampler(_ url: URL?, placement: WallpaperPlacement = .fill, home: URL) -> WallpaperSampler {
        WallpaperSampler(picture: { _ in url.map { (url: $0, placement: placement) } }, home: home)
    }

    @Test("R11.a: a picture filling the display with its top 300 rows white reads white behind the 32 pt bar")
    func whiteStrip() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "Pictures/strip.jpg")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try picture(at: url)
        let sample = await sampler(url, home: root).sample(request)
        let luminance = try #require(sample.luminance)
        #expect(luminance >= 0.95)
        // The same picture with its white rows under the strip's rows 201 to 286 reads dark.
        try picture(at: url, whiteRows: 150)
        let dark = try #require(await sampler(url, home: root).sample(request).luminance)
        #expect(dark <= 0.05)
    }

    @Test("R11.b: a picture in Downloads is not opened, so macOS asks nothing", .tags(.negative))
    func protectedFolder() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        for place in ["Downloads", "Desktop", "Documents", "Library/Mobile Documents/com~apple~CloudDocs"] {
            let url = root.appending(path: "\(place)/strip.jpg")
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try picture(at: url, width: 400, height: 300, whiteRows: 300)
            #expect(await sampler(url, home: root).sample(request) == .unknown(.protectedFolder), "\(place)")
        }
        #expect(WallpaperSampler.isProtected(URL(fileURLWithPath: "/Volumes/Backup/a.jpg"), home: root))
        #expect(!WallpaperSampler.isProtected(root.appending(path: "Pictures/a.jpg"), home: root))
        #expect(!WallpaperSampler.isProtected(root.appending(path: "Downloadsx/a.jpg"), home: root))
    }

    @Test(
        "R11.b: a guarded folder is known by its own path, before any link in it is followed, and links into one count",
        .tags(.negative))
    func guardedBeforeLinks() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileManager.default
        // Downloads is a link to a folder outside the guarded ones: its path alone makes it guarded.
        try files.createDirectory(at: root.appending(path: "Elsewhere"), withIntermediateDirectories: true)
        try files.createSymbolicLink(
            at: root.appending(path: "Downloads"), withDestinationURL: root.appending(path: "Elsewhere"))
        #expect(WallpaperSampler.isProtected(root.appending(path: "Downloads/a.jpg"), home: root))
        // Paths are compared without case, as the default APFS volume names files.
        #expect(WallpaperSampler.isProtected(root.appending(path: "downloads/a.jpg"), home: root))
        // File Provider folders, such as Box's or OneDrive's, are guarded too.
        #expect(WallpaperSampler.isProtected(root.appending(path: "Library/CloudStorage/Box/a.jpg"), home: root))
        // A link to a picture in Documents, and a folder link to Desktop, lead into guarded folders.
        for name in ["Documents", "Desktop", "Pictures"] {
            try files.createDirectory(at: root.appending(path: name), withIntermediateDirectories: true)
        }
        try files.createSymbolicLink(
            at: root.appending(path: "Pictures/link.jpg"), withDestinationURL: root.appending(path: "Documents/a.jpg"))
        try files.createSymbolicLink(
            at: root.appending(path: "Pictures/desk"), withDestinationURL: root.appending(path: "Desktop"))
        #expect(WallpaperSampler.isProtected(root.appending(path: "Pictures/link.jpg"), home: root))
        #expect(WallpaperSampler.isProtected(root.appending(path: "Pictures/desk/a.jpg"), home: root))
        #expect(!WallpaperSampler.isProtected(root.appending(path: "Elsewhere/a.jpg"), home: root))
    }

    @Test(
        "R11: a read that outlasts the deadline gives unknown at the deadline, not when the read ends",
        .tags(.negative))
    func deadline() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "Pictures/slow.jpg")
        let sampler = WallpaperSampler(
            picture: { _ in (url: url, placement: .fill) }, home: root,
            reader: { _, _, _ in
                Thread.sleep(forTimeInterval: 1.5)
                return .luminance(1)
            },
            timeLimit: .milliseconds(100))
        let start = ContinuousClock.now
        #expect(await sampler.sample(request) == .unknown(.timedOut))
        #expect(ContinuousClock.now - start < .milliseconds(800))
    }

    @Test("R11.a: a portrait photo stored on its side reads the rows macOS shows at the top, not the stored ones")
    func rotatedPhoto() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "Pictures/portrait.jpg")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Stored 400 × 300 with orientation 6, shown 300 × 400: the stored left 60 columns are the shown top 60 rows,
        // white, and the rest is black. Filling the display, the bar covers the shown rows 103 to 109: black.
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 1600, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 60, height: 300))
        let image = try #require(context.makeImage())
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let luminance = try #require(await sampler(url, home: root).sample(request).luminance)
        #expect(luminance <= 0.05)
    }

    @Test("R11.c: a video, a folder or a file that does not decode reads unknown", .tags(.negative))
    func notAStill() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let video = root.appending(path: "Aerial.mov")
        try Data("not a picture".utf8).write(to: video)
        let dynamic = root.appending(path: "Dynamic.madesktop")
        try FileManager.default.createDirectory(at: dynamic, withIntermediateDirectories: true)
        for url in [video, dynamic] {
            let sample = await sampler(url, home: root).sample(request)
            #expect(sample.luminance == nil, "\(url.lastPathComponent)")
            #expect(sample == .unknown(.notAStill), "\(url.lastPathComponent)")
        }
    }

    @Test("R11.d: a 65 MB file reads unknown within 2 s, and nothing else is read", .tags(.negative))
    func tooLarge() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "huge.jpg")
        #expect(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 65 * 1024 * 1024)
        try handle.close()
        let start = ContinuousClock.now
        #expect(await sampler(url, home: root).sample(request) == .unknown(.tooLarge))
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test("no desktop picture, or one fitted, centred or tiled, reads unknown", .tags(.negative))
    func noPictureOrOtherPlacement() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(await sampler(nil, home: root).sample(request) == .unknown(.noImage))
        let url = root.appending(path: "strip.jpg")
        try picture(at: url, width: 400, height: 300, whiteRows: 300)
        #expect(await sampler(url, placement: .other, home: root).sample(request) == .unknown(.placement))
    }
}
