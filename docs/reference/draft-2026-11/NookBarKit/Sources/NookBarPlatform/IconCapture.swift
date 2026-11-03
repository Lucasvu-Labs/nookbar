import AppKit
import ImageIO
import NookBarCore
import NookBarScannerInterface
import ScreenCaptureKit
import UniformTypeIdentifiers
import os

/// Pictures of items through ScreenCaptureKit, at the display's scale (BAR-02). Without Screen Recording access
/// it captures nothing and never asks, so the secondary bar falls back to app icons.
public struct ScreenCaptureIcons: IconCapturing {
    public init() {}

    public func images(of items: [MenuBarItem]) async -> [String: Data] {
        guard CGPreflightScreenCaptureAccess(), !items.isEmpty else { return [:] }
        guard let windows = await Self.shareableWindows() else { return [:] }
        var images: [String: Data] = [:]
        for item in items {
            guard let window = Self.targetWindow(for: item, in: windows),
                let image = await Self.capture(window, frame: item.frame),
                let data = Self.png(image)
            else { continue }
            images[item.id] = data
        }
        FurlLog.capture.debug("Captured \(images.count) of \(items.count) items")
        return images
    }

    public func luminance(of item: MenuBarItem) async -> [UInt8]? {
        guard CGPreflightScreenCaptureAccess(),
            let windows = await Self.shareableWindows(),
            let window = Self.targetWindow(for: item, in: windows),
            let image = await Self.capture(window, frame: item.frame)
        else { return nil }
        return Self.greyThumbnail(image)
    }

    /// Every window ScreenCaptureKit can capture, by window server ID, items out of view included.
    @concurrent
    private static func shareableWindows() async -> [UInt32: SCWindow]? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        else { return nil }
        return Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The item's own window when it has one, or the shared `MenuBarAgent` bar window containing the item's frame.
    private static func targetWindow(for item: MenuBarItem, in windows: [UInt32: SCWindow]) -> SCWindow? {
        if item.windowID != 0, let direct = windows[item.windowID] {
            return direct
        }
        let center = CGPoint(x: item.frame.midX, y: item.frame.midY)
        return windows.values.first { window in
            let app = window.owningApplication
            let isMenuBarHost =
                app?.bundleIdentifier == "com.apple.MenuBarAgent"
                || app?.applicationName == "MenuBarAgent"
            return isMenuBarHost && window.frame.height >= 18 && window.frame.height <= 50
                && window.frame.contains(center)
        }
    }

    /// When an item shares a wide `MenuBarAgent` bar window, returns the local slice to capture; `nil` for a
    /// single-item window.
    public static func cropRect(for itemFrame: CGRect, in windowFrame: CGRect) -> CGRect? {
        guard windowFrame.width > itemFrame.width + 16 else { return nil }
        let local = CGRect(
            x: itemFrame.minX - windowFrame.minX,
            y: itemFrame.minY - windowFrame.minY,
            width: itemFrame.width,
            height: itemFrame.height
        ).intersection(CGRect(origin: .zero, size: windowFrame.size))
        guard !local.isNull, local.width >= 1, local.height >= 1 else { return nil }
        return local
    }

    private static func capture(_ window: SCWindow, frame: CGRect) async -> CGImage? {
        let configuration = SCStreamConfiguration()
        let scale = 2.0
        configuration.width = max(1, Int(frame.width * scale))
        configuration.height = max(1, Int(frame.height * scale))
        if let crop = Self.cropRect(for: frame, in: window.frame) {
            configuration.sourceRect = crop
        }
        configuration.showsCursor = false
        configuration.capturesAudio = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The image scaled to 8×8 grey pixels, row by row, for `VisualHash`.
    static func greyThumbnail(_ image: CGImage) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: 64)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            return true
        }
        return drawn ? pixels : nil
    }
}

/// The frontmost app's menus and open menus, read without blocking for long.
public struct SystemMenuBarSurroundings: MenuBarSurroundings {
    public init() {}

    @concurrent
    public func appMenuRightEdge() async -> CGFloat? {
        guard AXIsProcessTrusted(),
            let pid = await MainActor.run(body: { NSWorkspace.shared.frontmostApplication?.processIdentifier })
        else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, MenuBarElementReader.messagingTimeout)
        guard let bar: AXUIElement = MenuBarElementReader.attribute(kAXMenuBarAttribute, of: app),
            let elements: [AXUIElement] = MenuBarElementReader.attribute(kAXChildrenAttribute, of: bar)
        else { return nil }
        return elements.compactMap(MenuBarElementReader.frame).map(\.maxX).max()
    }

    /// Menus sit at the pop-up menu level; popovers from status items are windows taller than the menu bar that
    /// hang from it.
    public func isMenuOpen() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let popUpLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        let ownPID = getpid()
        return list.contains { info in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds),
                (info[kCGWindowOwnerPID as String] as? Int32) != ownPID
            else { return false }
            if layer == popUpLevel { return frame.height > 30 }
            return layer >= statusLevel && layer < popUpLevel && frame.height > 60 && frame.minY < 60
        }
    }
}
