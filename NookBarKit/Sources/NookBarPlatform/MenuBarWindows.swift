import AppKit
import CoreGraphics
import NookBarCore

/// One window of the on-screen window list, as far as the main menu bar's check needs it.
public struct WindowFacts: Sendable {
    public var owner: String
    public var ownerPID: Int32
    public var layer: Int
    public var alpha: Double
    public var bounds: ScreenRect

    public init(owner: String, ownerPID: Int32 = 0, layer: Int, alpha: Double = 1, bounds: ScreenRect) {
        self.owner = owner
        self.ownerPID = ownerPID
        self.layer = layer
        self.alpha = alpha
        self.bounds = bounds
    }
}

/// Whether the main display's menu bar is on screen (HIDE-19, finding 10). On macOS 27 the Window Server draws each
/// display's menu bar as a window of its own at the main menu level, and a full-screen video takes the main display's
/// off screen. The check reads only owners, levels and bounds, which macOS gives without Screen Recording.
public struct MenuBarWindows: MenuBarWindowChecking {
    public init() {}

    @MainActor public var isMenuOpen: Bool {
        Self.menuOpen(
            in: Self.onScreen(), ownPID: getpid(), displays: Self.currentDisplays(),
            normalLevel: Int(CGWindowLevelForKey(.normalWindow)),
            popUpLevel: Int(CGWindowLevelForKey(.popUpMenuWindow)))
    }

    /// Whether a window with some area is at `popUpLevel`.
    nonisolated public static func menuOpen(in windows: [WindowFacts], popUpLevel: Int) -> Bool {
        menuOpen(in: windows, ownPID: -1, displays: [], normalLevel: 0, popUpLevel: popUpLevel)
    }

    /// Whether an external menu or popover attached below a display's menu bar is open (SPEC-005 R7).
    nonisolated public static func menuOpen(
        in windows: [WindowFacts], ownPID: Int32, displays: [DisplayMetrics], normalLevel: Int, popUpLevel: Int
    ) -> Bool {
        MenuBarWindowsFilter.isOpenMenu(
            windows.map { WindowSnapshot(ownerPID: $0.ownerPID, layer: $0.layer, alpha: $0.alpha, bounds: $0.bounds) },
            ownPID: ownPID, displays: displays, normalLevel: normalLevel, popUpLevel: popUpLevel)
    }

    /// The on-screen window list as owners, process IDs, levels, alphas and bounds.
    private static func onScreen() -> [WindowFacts] {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        return list.compactMap { window -> WindowFacts? in
            guard let owner = window[kCGWindowOwnerName as String] as? String,
                let layer = window[kCGWindowLayer as String] as? Int,
                let bounds = window[kCGWindowBounds as String] as? [String: Double]
            else { return nil }
            let ownerPID = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            let alpha = (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            return WindowFacts(
                owner: owner, ownerPID: ownerPID, layer: layer, alpha: alpha,
                bounds: ScreenRect(
                    x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0
                ))
        }
    }

    @MainActor
    private static func currentDisplays() -> [DisplayMetrics] {
        func rect(_ r: NSRect) -> ScreenRect {
            ScreenRect(x: Double(r.minX), y: Double(r.minY), width: Double(r.width), height: Double(r.height))
        }
        return NSScreen.screens.map { screen in
            DisplayMetrics(
                frame: rect(screen.frame), visibleFrame: rect(screen.visibleFrame),
                safeAreaTop: Double(screen.safeAreaInsets.top),
                auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea.map(rect),
                auxiliaryTopRightArea: screen.auxiliaryTopRightArea.map(rect),
                name: screen.localizedName)
        }
    }

    public var mainMenuBarOnScreen: Bool {
        let display = CGDisplayBounds(CGMainDisplayID())
        return Self.mainMenuBarShown(
            in: Self.onScreen(),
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

/// The windows at the menu bar's level for the style's overlays (R2, R9 of slice 11): owners, process IDs, numbers and
/// bounds, which macOS gives without Screen Recording, never names.
extension MenuBarWindows: MenuLevelWindowReading {
    public var menuLevel: Int {
        Int(CGWindowLevelForKey(.mainMenuWindow))
    }

    public func menuLevelWindows() -> [MenuLevelWindow]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        return Self.menuLevelWindows(in: list, ownProcess: getpid(), menuLevel: menuLevel)
    }

    /// The windows of `list` (front to back, as the window list gives it) at `menuLevel`, with their owners: the Window
    /// Server, this process by window number, another process named NookBar, or another app. A window without an owner,
    /// a level or bounds is left out.
    nonisolated public static func menuLevelWindows(in list: [[String: Any]], ownProcess: Int32, menuLevel: Int)
        -> [MenuLevelWindow]
    {
        list.compactMap { window -> MenuLevelWindow? in
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == menuLevel,
                let name = window[kCGWindowOwnerName as String] as? String,
                let bounds = window[kCGWindowBounds as String] as? [String: Double]
            else { return nil }
            let process = window[kCGWindowOwnerPID as String] as? Int32
            let owner: MenuLevelWindow.Owner
            if name == "Window Server" {
                owner = .windowServer
            } else if process == ownProcess, let number = window[kCGWindowNumber as String] as? Int {
                owner = .this(window: number)
            } else if name == "NookBar" {
                owner = .otherNookBar
            } else {
                owner = .other
            }
            return MenuLevelWindow(
                owner: owner,
                bounds: ScreenRect(
                    x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0
                ))
        }
    }
}
