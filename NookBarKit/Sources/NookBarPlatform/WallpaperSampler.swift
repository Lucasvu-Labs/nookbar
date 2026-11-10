import AppKit
import ImageIO
import NookBarCore
import Synchronization

/// The wallpaper strip behind a display's menu bar, read from the desktop picture's file (STYLE-15, R11 of slice 11):
/// never from the screen, so no permission is asked. It reads nothing in a folder macOS guards with a Files and Folders
/// prompt, nothing larger than `mostBytes` or `mostPixels`, only stills, and gives up after `deadline`; whatever it
/// cannot read is unknown. It logs nothing, and no path leaves it.
public struct WallpaperSampler: WallpaperSampling {
    public static let mostBytes = 64 * 1024 * 1024
    public static let mostPixels = 100_000_000.0
    public static let thumbnailSize = 256
    public static let deadline: Duration = .seconds(2)

    /// The desktop picture of a display and how it is placed, on the main actor where AppKit gives them.
    public typealias Picture = @MainActor @Sendable (DisplayKey?) -> (url: URL, placement: WallpaperPlacement)?
    /// Reads a picture's strip: `read(_:placement:request:)`, or a test's.
    public typealias Reader = @Sendable (URL, WallpaperPlacement, WallpaperRequest) -> WallpaperSample

    private let picture: Picture
    private let home: URL
    private let reader: Reader
    private let timeLimit: Duration

    /// `picture` gives a display's desktop picture: `NSWorkspace`'s by default; `home` is the folder whose Desktop,
    /// Documents, Downloads, iCloud Drive and File Provider folders are not read; `reader` and `timeLimit` are for tests.
    public init(
        picture: @escaping Picture = WallpaperSampler.desktopPicture, home: URL = URL.homeDirectory,
        reader: @escaping Reader = { WallpaperSampler.read($0, placement: $1, request: $2) },
        timeLimit: Duration = WallpaperSampler.deadline
    ) {
        self.picture = picture
        self.home = home
        self.reader = reader
        self.timeLimit = timeLimit
    }

    public func sample(_ request: WallpaperRequest) async -> WallpaperSample {
        guard let (url, placement) = await picture(request.display) else { return .unknown(.noImage) }
        guard placement != .other else { return .unknown(.placement) }
        if Self.isProtected(url, home: home) { return .unknown(.protectedFolder) }
        let reader = reader
        return await Self.withDeadline(timeLimit) {
            reader(url, placement, request)
        } ?? .unknown(.timedOut)
    }

    /// The folders under the home folder that macOS guards with a Files and Folders prompt, or that File Provider fills.
    static let guardedFolders = [
        "Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage",
    ]
    /// How many links `isProtected` follows before it gives up and treats the path as guarded.
    static let mostLinks = 32

    /// Whether `url` is in a folder macOS asks the user about before an app reads it: the home folder's Desktop,
    /// Documents and Downloads, iCloud Drive, a File Provider folder, or a volume under `/Volumes`. The path is walked
    /// one folder at a time from the root, and each folder is compared with the guarded ones before anything in it is
    /// looked at; a link is followed only outside them, so no file-system call ever reaches inside one.
    public static func isProtected(_ url: URL, home: URL) -> Bool {
        let bases = Set([home.standardizedFileURL.path, home.standardizedFileURL.resolvingSymlinksInPath().path])
        // Compared without case, as the default APFS volume names files.
        let guarded = (bases.flatMap { base in guardedFolders.map { base + "/" + $0 } } + ["/Volumes"]).map {
            $0.lowercased()
        }
        func isGuarded(_ path: String) -> Bool {
            // Foundation names `/private/var` as `/var`; either form is the same folder.
            let lowered = path.lowercased()
            let forms =
                lowered.hasPrefix("/private/") ? [lowered, String(lowered.dropFirst("/private".count))] : [lowered]
            return forms.contains { form in guarded.contains { form == $0 || form.hasPrefix($0 + "/") } }
        }
        var rest = components(of: url.path)
        var walked: [String] = []
        var links = 0
        while !rest.isEmpty {
            let next = rest.removeFirst()
            let path = "/" + (walked + [next]).joined(separator: "/")
            if isGuarded(path) { return true }
            if let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
                links += 1
                guard links <= mostLinks else { return true }
                let target =
                    destination.hasPrefix("/") ? destination : "/" + (walked + [destination]).joined(separator: "/")
                rest = components(of: target) + rest
                walked = []
                continue
            }
            walked.append(next)
        }
        return false
    }

    /// `path`'s folders and name from the root, with `.` dropped and `..` taken back, without the file system.
    static func components(of path: String) -> [String] {
        var parts: [String] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch part {
            case ".": continue
            case "..": _ = parts.popLast()
            default: parts.append(String(part))
            }
        }
        return parts
    }

    /// Reads the strip: the file's size, the image's pixels, a thumbnail at most `thumbnailSize` wide or tall, and the
    /// mean of each of the strip's pixels' WCAG relative luminance.
    public static func read(_ url: URL, placement: WallpaperPlacement, request: WallpaperRequest) -> WallpaperSample {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values?.isRegularFile == true else { return .unknown(.notAStill) }
        guard let size = values?.fileSize, size <= mostBytes else { return .unknown(.tooLarge) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetCount(source) > 0,
            let type = CGImageSourceGetType(source), !(type as String).isEmpty,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let storedWidth = properties[kCGImagePropertyPixelWidth] as? Double,
            let storedHeight = properties[kCGImagePropertyPixelHeight] as? Double
        else { return .unknown(.notAStill) }
        guard storedWidth * storedHeight <= mostPixels else { return .unknown(.tooLarge) }
        // The thumbnail is turned as macOS shows the picture: orientations 5 to 8 swap its width and height.
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let (width, height) = (5...8).contains(orientation) ? (storedHeight, storedWidth) : (storedWidth, storedHeight)
        guard
            let strip = WallpaperFit.strip(
                imageWidth: width, imageHeight: height, displayWidth: request.displayWidth,
                displayHeight: request.displayHeight, barHeight: request.barHeight, placement: placement),
            let thumbnail = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: thumbnailSize,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary)
        else { return .unknown(.unreadable) }
        return meanLuminance(of: thumbnail, strip: strip, imageWidth: width, imageHeight: height)
            .map { .luminance($0) } ?? .unknown(.unreadable)
    }

    /// The mean WCAG relative luminance of `image`'s pixels inside `strip`, which is in the full image's pixels.
    static func meanLuminance(of image: CGImage, strip: ScreenRect, imageWidth: Double, imageHeight: Double) -> Double?
    {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = context.data
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let scaleX = Double(width) / imageWidth
        let scaleY = Double(height) / imageHeight
        let left = max(0, min(width - 1, Int((strip.minX * scaleX).rounded(.down))))
        let right = max(left + 1, min(width, Int((strip.maxX * scaleX).rounded(.up))))
        let top = max(0, min(height - 1, Int((strip.minY * scaleY).rounded(.down))))
        let bottom = max(top + 1, min(height, Int((strip.maxY * scaleY).rounded(.up))))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var total = 0.0
        var count = 0
        // The context's first row in memory is the image's top row.
        for row in top..<bottom {
            for column in left..<right {
                let offset = (row * width + column) * 4
                let alpha = Double(pixels[offset + 3]) / 255
                func channel(_ index: Int) -> Double {
                    alpha > 0 ? Double(pixels[offset + index]) / 255 / alpha : 0
                }
                total += StyleColor(red: channel(0), green: channel(1), blue: channel(2)).luminance
                count += 1
            }
        }
        return count > 0 ? total / Double(count) : nil
    }

    /// `NSWorkspace`'s desktop picture of the display with `key`, or of the main display when `key` is nil, and how it
    /// is placed: proportionally with clipping is a fill, scaled on both axes a stretch, anything else not read.
    @MainActor
    public static func desktopPicture(_ key: DisplayKey?) -> (url: URL, placement: WallpaperPlacement)? {
        // A nil key stands for the main display, the one with the menu bar, which is `screens.first`, not the key
        // window's `NSScreen.main`.
        let screen = NSScreen.screens.first { key != nil && DisplayKeys.key(of: $0) == key } ?? NSScreen.screens.first
        guard let screen, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let options = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
        let scaling = (options[.imageScaling] as? NSNumber).flatMap { NSImageScaling(rawValue: $0.uintValue) }
        let clipping = (options[.allowClipping] as? NSNumber)?.boolValue ?? false
        let placement: WallpaperPlacement =
            switch scaling {
            case .scaleProportionallyUpOrDown?: clipping ? .fill : .other
            case .scaleAxesIndependently?: .stretch
            default: .other
            }
        return (url, placement)
    }

    /// `work`'s result, or nil as soon as `deadline` passes first. The work runs in a task of its own, which is not
    /// waited for after the deadline: an image read cannot be cancelled, and its late result is dropped.
    static func withDeadline<T: Sendable>(_ deadline: Duration, _ work: @escaping @Sendable () -> T) async -> T? {
        await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            let once = ResumeOnce(continuation)
            let timer = Task.detached {
                try? await Task.sleep(for: deadline)
                once.resume(nil)
            }
            Task.detached(priority: .utility) {
                let value = work()
                // Resumed before the timer is woken, so that a finished read is never taken for a late one.
                once.resume(value)
                timer.cancel()
            }
        }
    }
}

/// A continuation resumed by whichever of its callers comes first; the later ones do nothing.
private final class ResumeOnce<T: Sendable>: Sendable {
    private let continuation: Mutex<CheckedContinuation<T, Never>?>

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = Mutex(continuation)
    }

    func resume(_ value: T) {
        continuation.withLock { $0.take() }?.resume(returning: value)
    }
}
