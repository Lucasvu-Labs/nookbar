import CoreGraphics
import Foundation
import ImageIO
import NookBarCore
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Pictures of items cut from one capture of the menu bar (BAR-02, R2): `SCScreenshotManager.captureImage(in:)`, which
/// S0's G7 saw capture each menu bar at the display's pixel scale. It captures nothing while Screen Recording is not
/// granted, read with the check that never prompts, so it never makes macOS ask (ADR-FURL-2026-11-07-001). Pictures
/// stay in memory as PNG data (INV3).
public struct MenuBarPictures: ItemPictureCapturing {
    /// One captured menu bar image alongside its scale and whether it holds a transparent backdrop.
    public struct CapturedBar: Sendable {
        public var image: CGImage
        public var pointScale: Double
        public var hasTransparentBackground: Bool

        public init(image: CGImage, pointScale: Double, hasTransparentBackground: Bool = false) {
            self.image = image
            self.pointScale = pointScale
            self.hasTransparentBackground = hasTransparentBackground
        }
    }

    /// What the adapter needs of macOS; tests replace each call, so that no test captures the screen.
    public struct System: Sendable {
        public var granted: @Sendable () -> Bool
        /// Attempts to capture the Window Server `Menubar` window alone with a transparent backdrop.
        public var captureWindow: @Sendable (ScreenRect) async -> CapturedBar?
        /// Captures the display's menu bar excluding NookBar's windows (or rect fallback).
        public var captureFallback: @Sendable (ScreenRect) async -> CapturedBar?

        public init(
            granted: @escaping @Sendable () -> Bool,
            captureWindow: @escaping @Sendable (ScreenRect) async -> CapturedBar?,
            captureFallback: @escaping @Sendable (ScreenRect) async -> CapturedBar?
        ) {
            self.granted = granted
            self.captureWindow = captureWindow
            self.captureFallback = captureFallback
        }

        public init(granted: @escaping @Sendable () -> Bool, capture: @escaping @Sendable (CGRect) async -> CGImage?) {
            self.granted = granted
            self.captureWindow = { _ in nil }
            self.captureFallback = { rect in
                let cgRect = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
                guard let image = await capture(cgRect), rect.width > 0 else { return nil }
                return CapturedBar(
                    image: image, pointScale: Double(image.width) / rect.width, hasTransparentBackground: false)
            }
        }

        public static let macOS = System(
            granted: { CGPreflightScreenCaptureAccess() },
            captureWindow: { menuBar in await MenuBarPictures.captureMenubarWindow(menuBar) },
            captureFallback: { menuBar in await MenuBarPictures.captureExcludingOwnWindows(menuBar) })
    }

    private let system: System

    public init(system: System = .macOS) {
        self.system = system
    }

    public func capture(_ frames: [ItemKey: ScreenRect], menuBar: ScreenRect) async -> [ItemKey: ItemPicture] {
        await capture(PictureCaptureRequest(items: frames, menuBar: menuBar)).items
    }

    public func capture(_ request: PictureCaptureRequest) async -> PictureCaptureResult {
        guard (!request.items.isEmpty || !request.system.isEmpty),
            request.menuBar.width > 0, request.menuBar.height > 0, system.granted()
        else { return PictureCaptureResult() }

        let chosen: CapturedBar
        if let windowBar = await system.captureWindow(request.menuBar),
            Self.hasTransparentBackdrop(windowBar.image),
            Self.hasVisibleForeground(windowBar.image)
        {
            chosen = CapturedBar(
                image: windowBar.image, pointScale: windowBar.pointScale, hasTransparentBackground: true)
        } else if let fallback = await system.captureFallback(request.menuBar) {
            chosen = fallback
        } else {
            return PictureCaptureResult()
        }

        let scale = Double(chosen.image.width) / request.menuBar.width
        var itemCrops: [ItemKey: CroppedPart] = [:]
        for (key, frame) in request.items {
            if let cropped = Self.prepareCrop(
                frame, from: chosen.image, in: request.menuBar, scale: scale,
                hasTransparentBackground: chosen.hasTransparentBackground)
            {
                itemCrops[key] = cropped
            }
        }
        var systemCrops: [Int: CroppedPart] = [:]
        for (position, frame) in request.system {
            if let cropped = Self.prepareCrop(
                frame, from: chosen.image, in: request.menuBar, scale: scale,
                hasTransparentBackground: chosen.hasTransparentBackground)
            {
                systemCrops[position] = cropped
            }
        }
        let sharedBand =
            chosen.hasTransparentBackground
            ? Self.sharedVerticalInkBand(
                crops: Array(itemCrops.values) + Array(systemCrops.values),
                imageHeight: chosen.image.height, scale: scale)
            : nil
        let items = Self.finalizePictures(
            itemCrops, sharedBand: sharedBand, scale: scale,
            hasTransparentBackground: chosen.hasTransparentBackground)
        let systemItems = Self.finalizePictures(
            systemCrops, sharedBand: sharedBand, scale: scale,
            hasTransparentBackground: chosen.hasTransparentBackground)
        return PictureCaptureResult(items: items, system: systemItems)
    }

    private struct CroppedPart {
        var image: CGImage
        var cropY: Int
        var frameWidth: Double
    }

    private static func prepareCrop(
        _ frame: ScreenRect, from image: CGImage, in menuBar: ScreenRect, scale: Double,
        hasTransparentBackground: Bool
    ) -> CroppedPart? {
        guard let crop = PixelRect.crop(frame, in: menuBar, scale: scale),
            let rawPart = image.cropping(
                to: CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height))
        else { return nil }
        let part = hasTransparentBackground ? trimHorizontalTransparentBounds(of: rawPart) : rawPart
        return CroppedPart(image: part, cropY: crop.y, frameWidth: frame.width)
    }

    /// Computes one shared vertical ink slice (`alpha >= 8`) across all crops when a transparent `Menubar` capture
    /// exceeds 24 pt at `scale`, keeping every item aligned to the exact same horizontal baseline.
    static func sharedVerticalInkBand(
        crops: [CGImage], imageHeight: Int, scale: Double, cropYs: [Int]? = nil
    ) -> Range<Int>? {
        let minBandHeight = min(imageHeight, max(1, Int((24.0 * scale).rounded())))
        guard imageHeight > minBandHeight, !crops.isEmpty else { return nil }
        var minGlobalY: Int?
        var maxGlobalY: Int?
        for (index, part) in crops.enumerated() {
            let baseCropY = cropYs.map { $0[index] } ?? 0
            guard let (bytes, width, height) = pixelBytes(of: part), width > 0, height > 0 else { continue }
            for y in 0..<height {
                var rowHasInk = false
                let rowOffset = y * width * 4
                for x in 0..<width where bytes[rowOffset + x * 4 + 3] >= 8 {
                    rowHasInk = true
                    break
                }
                if rowHasInk {
                    let globalY = baseCropY + y
                    minGlobalY = minGlobalY.map { min($0, globalY) } ?? globalY
                    maxGlobalY = maxGlobalY.map { max($0, globalY) } ?? globalY
                }
            }
        }
        guard let minY = minGlobalY, let maxY = maxGlobalY else { return nil }
        let margin = max(2, Int((2.0 * scale).rounded()))
        let rawTop = max(0, minY - margin)
        let rawBottom = min(imageHeight - 1, maxY + margin)
        let targetHeight = min(imageHeight, max(rawBottom - rawTop + 1, minBandHeight))
        let inkCenter = Double(minY + maxY + 1) / 2.0
        var bandTop = Int((inkCenter - Double(targetHeight) / 2.0).rounded())
        if bandTop > rawTop { bandTop = rawTop }
        if bandTop + targetHeight - 1 < rawBottom { bandTop = rawBottom - targetHeight + 1 }
        bandTop = min(max(0, bandTop), imageHeight - targetHeight)
        return bandTop..<(bandTop + targetHeight)
    }

    private static func sharedVerticalInkBand(
        crops: [CroppedPart], imageHeight: Int, scale: Double
    ) -> Range<Int>? {
        sharedVerticalInkBand(
            crops: crops.map(\.image), imageHeight: imageHeight, scale: scale, cropYs: crops.map(\.cropY))
    }

    private static func finalizePictures<Key: Hashable>(
        _ crops: [Key: CroppedPart], sharedBand: Range<Int>?, scale: Double, hasTransparentBackground: Bool
    ) -> [Key: ItemPicture] {
        var result: [Key: ItemPicture] = [:]
        for (key, crop) in crops {
            var part = crop.image
            if let sharedBand {
                let localTop = max(0, sharedBand.lowerBound - crop.cropY)
                let localBottom = min(part.height, sharedBand.upperBound - crop.cropY)
                if localBottom > localTop, (localTop > 0 || localBottom < part.height),
                    let sliced = part.cropping(
                        to: CGRect(x: 0, y: localTop, width: part.width, height: localBottom - localTop))
                {
                    part = sliced
                }
            }
            guard let png = Self.png(part) else { continue }
            let pointWidth =
                hasTransparentBackground && scale > 0
                ? Double(part.width) / scale
                : crop.frameWidth
            result[key] = ItemPicture(
                png: png, pixelWidth: part.width, pixelHeight: part.height, pointWidth: pointWidth, pointScale: scale,
                hasTransparentBackground: hasTransparentBackground,
                glyphsAreLight: Self.glyphsAreLight(in: part, hasTransparentBackground: hasTransparentBackground))
        }
        return result
    }

    /// Trims blank transparent columns on the left and right edges while keeping the bar height and 2 px side margin.
    static func trimHorizontalTransparentBounds(of image: CGImage, margin: Int = 2) -> CGImage {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0, let (bytes, bw, bh) = pixelBytes(of: image), bw == width, bh == height else {
            return image
        }
        var firstNonEmpty: Int?
        var lastNonEmpty: Int?
        for x in 0..<width {
            var hasInk = false
            for y in 0..<height where bytes[(y * width + x) * 4 + 3] >= 8 {
                hasInk = true
                break
            }
            if hasInk {
                if firstNonEmpty == nil { firstNonEmpty = x }
                lastNonEmpty = x
            }
        }
        guard let first = firstNonEmpty, let last = lastNonEmpty else { return image }
        let left = max(0, first - margin)
        let right = min(width - 1, last + margin)
        guard left > 0 || right < width - 1 else { return image }
        let trimmedRect = CGRect(x: left, y: 0, width: right - left + 1, height: height)
        return image.cropping(to: trimmedRect) ?? image
    }

    /// Whether edge border pixels carry a transparent alpha channel rather than an opaque desktop fill.
    static func hasTransparentBackdrop(_ image: CGImage) -> Bool {
        guard let (bytes, width, height) = pixelBytes(of: image) else { return false }
        let borderRows = Array(Set([0, min(1, height - 1), max(0, height - 2), height - 1]))
        var sampled = 0
        var transparent = 0
        let xStep = max(1, width / 128)
        for y in borderRows {
            var x = 0
            while x < width {
                let alpha = bytes[(y * width + x) * 4 + 3]
                sampled += 1
                if alpha <= 16 { transparent += 1 }
                x += xStep
            }
        }
        return sampled > 0 && transparent * 2 >= sampled
    }

    /// Whether the captured bar has at least some opaque glyph pixels rather than an empty clear frame.
    static func hasVisibleForeground(_ image: CGImage) -> Bool {
        guard let (bytes, width, height) = pixelBytes(of: image) else { return false }
        let stepX = max(1, width / 320)
        let stepY = max(1, height / 16)
        var hits = 0
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                if bytes[(y * width + x) * 4 + 3] >= 32 {
                    hits += 1
                    if hits >= 4 { return true }
                }
                x += stepX
            }
            y += stepY
        }
        return false
    }

    /// Whether opaque glyph pixels in a transparent-background capture are predominantly monochrome light (`>= 0.5`
    /// luminance) or monochrome dark (`< 0.5` luminance), returning `nil` for saturated colored glyphs that already
    /// remain legible without a contrasting backing pill.
    static func glyphsAreLight(in image: CGImage, hasTransparentBackground: Bool) -> Bool? {
        guard hasTransparentBackground, let (bytes, width, height) = pixelBytes(of: image) else { return nil }
        var totalWeight = 0.0
        var totalLuminance = 0.0
        var totalChroma = 0.0
        for index in 0..<(width * height) {
            let offset = index * 4
            let alpha = Double(bytes[offset + 3]) / 255
            guard alpha >= 0.125 else { continue }
            let red = min(max(Double(bytes[offset]) / 255 / alpha, 0), 1)
            let green = min(max(Double(bytes[offset + 1]) / 255 / alpha, 0), 1)
            let blue = min(max(Double(bytes[offset + 2]) / 255 / alpha, 0), 1)
            let chroma = max(red, max(green, blue)) - min(red, min(green, blue))
            totalWeight += alpha
            totalLuminance += alpha * StyleColor(red: red, green: green, blue: blue).luminance
            totalChroma += alpha * chroma
        }
        guard totalWeight > 0 else { return nil }
        let avgLum = totalLuminance / totalWeight
        let avgChroma = totalChroma / totalWeight
        if avgLum < 0.5, avgChroma >= 0.25, avgLum >= 0.12 {
            return nil
        }
        return avgLum >= 0.5
    }

    private static func pixelBytes(of image: CGImage) -> (bytes: [UInt8], width: Int, height: Int)? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
            let space = CGColorSpace(name: CGColorSpace.sRGB) ?? Optional(CGColorSpaceCreateDeviceRGB())
        else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drew = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                let context = CGContext(
                    data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drew ? (bytes, width, height) : nil
    }

    private static func captureMenubarWindow(_ menuBar: ScreenRect) async -> CapturedBar? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        else { return nil }
        let mainMenuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        guard
            let window = content.windows.first(where: { win in
                win.windowLayer == mainMenuLevel
                    && (win.title == "Menubar" || win.owningApplication?.applicationName == "Window Server")
                    && abs(Double(win.frame.minX) - menuBar.x) <= 2
                    && abs(Double(win.frame.minY) - menuBar.y) <= 2
                    && abs(Double(win.frame.width) - menuBar.width) <= 2
            })
        else { return nil }
        let display = matchingDisplay(for: menuBar, in: content.displays)
        let scale = DisplayScale.scale(for: display)
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int((Double(window.frame.width) * scale).rounded()))
        configuration.height = max(1, Int((Double(window.frame.height) * scale).rounded()))
        configuration.captureResolution = .best
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.backgroundColor = .clear
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard
            let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        else { return nil }
        return CapturedBar(image: image, pointScale: scale, hasTransparentBackground: true)
    }

    private static func captureExcludingOwnWindows(_ menuBar: ScreenRect) async -> CapturedBar? {
        if let image = await MenuBarCapture.withoutOwnWindows(menuBar), menuBar.width > 0 {
            return CapturedBar(
                image: image, pointScale: Double(image.width) / menuBar.width, hasTransparentBackground: false)
        }
        let wanted = CGRect(x: menuBar.x, y: menuBar.y, width: menuBar.width, height: menuBar.height)
        guard let image = try? await SCScreenshotManager.captureImage(in: wanted), menuBar.width > 0 else { return nil }
        return CapturedBar(
            image: image, pointScale: Double(image.width) / menuBar.width, hasTransparentBackground: false)
    }

    private static func matchingDisplay(for menuBar: ScreenRect, in displays: [SCDisplay]) -> SCDisplay? {
        let center = CGPoint(x: menuBar.x + menuBar.width / 2, y: menuBar.y + menuBar.height / 2)
        return displays.first { $0.frame.contains(center) } ?? displays.first
    }

    /// `image` as PNG data, in memory.
    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
