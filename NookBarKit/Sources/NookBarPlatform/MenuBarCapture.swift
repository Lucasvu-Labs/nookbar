import CoreGraphics
import Foundation
import NookBarCore
import ScreenCaptureKit

/// Pictures of parts of the menu bar without NookBar's own windows (RULE-08, STYLE-16; D2, D5 of slice 14): an item's
/// frame as 8 × 8 grey levels for the icon-changed rule, and a bar strip's mean luminance for the contrast check. It
/// captures only while Screen Recording is granted, read with the check that never prompts (ADR-FURL-2026-11-16-001),
/// and only through ScreenCaptureKit.
public struct MenuBarCapture: MenuBarCapturing {
    /// Screen Recording, read without a prompt.
    public typealias Granted = @Sendable () -> Bool
    /// A picture of `rect` (in the coordinates of events) at `width` × `height` pixels, with this process's windows
    /// left out; nil when it cannot be taken.
    public typealias Capture = @Sendable (ScreenRect, Int, Int) async -> CGImage?

    private let granted: Granted
    private let capture: Capture

    public init(
        granted: @escaping Granted = { CGPreflightScreenCaptureAccess() },
        capture: @escaping Capture = MenuBarCapture.withoutOwnWindows
    ) {
        self.granted = granted
        self.capture = capture
    }

    public func grays(of frame: ScreenRect) async -> [UInt8]? {
        guard granted(), let image = await capture(frame, IconHash.side * 2, IconHash.side * 2) else { return nil }
        return Self.levels(of: image, side: IconHash.side)
    }

    public func luminance(of strip: ScreenRect) async -> Double? {
        guard granted(), let image = await capture(strip, 64, 4) else { return nil }
        return Self.meanLuminance(of: image)
    }

    /// `image` drawn into `side` × `side` grey levels, row by row from the top left.
    static func levels(of image: CGImage, side: Int) -> [UInt8]? {
        let space = CGColorSpaceCreateDeviceGray()
        guard
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: space,
                bitmapInfo: CGImageAlphaInfo.none.rawValue),
            let data = context.data
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side)
        return (0..<(side * side)).map { pixels[$0] }
    }

    /// The mean WCAG relative luminance of `image`'s pixels.
    static func meanLuminance(of image: CGImage) -> Double? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = context.data
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var total = 0.0
        for index in 0..<(width * height) {
            let offset = index * 4
            let alpha = Double(pixels[offset + 3]) / 255
            func channel(_ at: Int) -> Double { alpha > 0 ? Double(pixels[offset + at]) / 255 / alpha : 0 }
            total += StyleColor(red: channel(0), green: channel(1), blue: channel(2)).luminance
        }
        return total / Double(width * height)
    }

    /// The windows a capture leaves out (R5.a of slice 14): those whose `owner` is this process.
    static func ownWindows<Window>(_ windows: [Window], own: pid_t = getpid(), owner: (Window) -> pid_t?) -> [Window] {
        windows.filter { owner($0) == own }
    }

    /// ScreenCaptureKit's full-scale picture of `rect` on its display, without any window of this process.
    public static func withoutOwnWindows(_ rect: ScreenRect) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        else { return nil }
        let wanted = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        guard
            let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: wanted.midX, y: wanted.midY)) })
        else { return nil }
        let scale = DisplayScale.scale(for: display)
        return await capture(
            wanted: wanted, on: display, windows: content.windows,
            width: max(1, Int((rect.width * scale).rounded())),
            height: max(1, Int((rect.height * scale).rounded())))
    }

    /// ScreenCaptureKit's picture of `rect` on the display that holds it, without any window of this process.
    public static func withoutOwnWindows(_ rect: ScreenRect, width: Int, height: Int) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        else { return nil }
        let wanted = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        guard
            let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: wanted.midX, y: wanted.midY)) })
        else { return nil }
        return await capture(wanted: wanted, on: display, windows: content.windows, width: width, height: height)
    }

    private static func capture(
        wanted: CGRect, on display: SCDisplay, windows: [SCWindow], width: Int, height: Int
    ) async -> CGImage? {
        let filter = SCContentFilter(
            display: display, excludingWindows: ownWindows(windows) { $0.owningApplication?.processID })
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = wanted.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.capturesAudio = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
