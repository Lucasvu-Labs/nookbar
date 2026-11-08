import CoreGraphics
import NookBarCore

/// One window of the on-screen window list, as far as the main menu bar's check needs it.
public struct WindowFacts: Sendable {
    public var owner: String
    public var layer: Int
    public var bounds: ScreenRect

    public init(owner: String, layer: Int, bounds: ScreenRect) {
        self.owner = owner
        self.layer = layer
        self.bounds = bounds
    }
}

/// Whether the main display's menu bar is on screen (HIDE-19, finding 10). On macOS 27 the Window Server draws each
/// display's menu bar as a window of its own at the main menu level, and a full-screen video takes the main display's
/// off screen. The check reads only owners, levels and bounds, which macOS gives without Screen Recording.
public struct MenuBarWindows: MenuBarWindowChecking {
    public init() {}

    public var mainMenuBarOnScreen: Bool {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        let windows = list.compactMap { window -> WindowFacts? in
            guard let owner = window[kCGWindowOwnerName as String] as? String,
                let layer = window[kCGWindowLayer as String] as? Int,
                let bounds = window[kCGWindowBounds as String] as? [String: Double]
            else { return nil }
            return WindowFacts(
                owner: owner, layer: layer,
                bounds: ScreenRect(
                    x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0
                ))
        }
        let display = CGDisplayBounds(CGMainDisplayID())
        return Self.mainMenuBarShown(
            in: windows,
            mainDisplay: ScreenRect(
                x: Double(display.minX), y: Double(display.minY), width: Double(display.width),
                height: Double(display.height)),
            menuLevel: Int(CGWindowLevelForKey(.mainMenuWindow)))
    }

    /// Whether a window of the Window Server at `menuLevel` starts at the main display's top left corner and spans its
    /// width, give or take a point.
    nonisolated public static func mainMenuBarShown(in windows: [WindowFacts], mainDisplay: ScreenRect, menuLevel: Int)
        -> Bool
    {
        windows.contains { window in
            window.owner == "Window Server" && window.layer == menuLevel
                && abs(window.bounds.x - mainDisplay.x) <= 1 && abs(window.bounds.y - mainDisplay.y) <= 1
                && abs(window.bounds.width - mainDisplay.width) <= 1
        }
    }
}
