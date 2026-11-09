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
    /// What the adapter needs of macOS; tests replace each call, so that no test captures the screen.
    public struct System: Sendable {
        public var granted: @Sendable () -> Bool
        /// A picture of `rect`, in the coordinates of events, at the display's pixel scale; nil when it fails.
        public var capture: @Sendable (CGRect) async -> CGImage?

        public init(granted: @escaping @Sendable () -> Bool, capture: @escaping @Sendable (CGRect) async -> CGImage?) {
            self.granted = granted
            self.capture = capture
        }

        public static let macOS = System(
            granted: { CGPreflightScreenCaptureAccess() },
            capture: { rect in try? await SCScreenshotManager.captureImage(in: rect) })
    }

    private let system: System

    public init(system: System = .macOS) {
        self.system = system
    }

    public func capture(_ frames: [ItemKey: ScreenRect], menuBar: ScreenRect) async -> [ItemKey: ItemPicture] {
        guard !frames.isEmpty, menuBar.width > 0, menuBar.height > 0, system.granted() else { return [:] }
        let rect = CGRect(x: menuBar.x, y: menuBar.y, width: menuBar.width, height: menuBar.height)
        guard let image = await system.capture(rect) else { return [:] }
        let scale = Double(image.width) / menuBar.width
        var pictures: [ItemKey: ItemPicture] = [:]
        for (key, frame) in frames {
            guard let crop = PixelRect.crop(frame, in: menuBar, scale: scale),
                let part = image.cropping(
                    to: CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)),
                let png = Self.png(part)
            else { continue }
            pictures[key] = ItemPicture(png: png, pixelWidth: part.width, pixelHeight: part.height)
        }
        return pictures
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
