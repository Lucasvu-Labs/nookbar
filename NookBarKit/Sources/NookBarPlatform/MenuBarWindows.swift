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
///
/// On macOS 26 alone, where the bar may be transparent with no such window, Control Center's and SystemUIServer's
/// windows count too, known by their processes' bundle IDs, never by their localized names. Nobody measured these
/// window lists on a macOS 26 Mac yet (ADR-FURL-2026-11-26-006, R3 and R4 of SPEC-FURL-2026-11-28-001).
public struct MenuBarWindows: MenuBarWindowChecking {
    /// Whether the macOS 26 fallbacks run: the composition root passes the running system's major version.
    private let macOS26Fallbacks: Bool

    public init(osMajorVersion: Int) {
        macOS26Fallbacks = osMajorVersion < 27
    }

    /// The processes that host status items, by bundle ID: since macOS 26 Control Center hosts every status item's
    /// window (ADR-FURL-2026-11-28-001), and SystemUIServer hosts a few of Apple's own.
    nonisolated static let statusHosts: Set<String> = ["com.apple.controlcenter", "com.apple.systemuiserver"]

    /// The bundle ID of the process with `pid`, as the window list's owners are looked up for the drag check too.
    nonisolated static func runningBundle(_ pid: Int32) -> String? {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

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

    @MainActor public var mainMenuBarOnScreen: Bool {
        let display = CGDisplayBounds(CGMainDisplayID())
        let mainDisplay = ScreenRect(
            x: Double(display.minX), y: Double(display.minY), width: Double(display.width),
            height: Double(display.height))
        let windows = Self.onScreen()
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        if Self.mainMenuBarShown(
            in: windows, mainDisplay: mainDisplay, menuLevel: menuLevel, macOS26Fallbacks: macOS26Fallbacks,
            bundleOf: Self.runningBundle)
        {
            return true
        }
        // The displays are read only when a status item alone could tell, on macOS 26 (R4).
        guard macOS26Fallbacks, Self.currentDisplays().first.map(StyleGeometry.paints(on:)) == true else {
            return false
        }
        return Self.mainMenuBarShown(
            in: windows, mainDisplay: mainDisplay, menuLevel: menuLevel, macOS26Fallbacks: true, topBarVisible: true,
            bundleOf: Self.runningBundle)
    }

    /// Whether a window of the Window Server at `menuLevel` starts at the main display's top left corner and spans its
    /// width, give or take a point. On macOS 26 alone (`macOS26Fallbacks`), a window of a status host at `menuLevel`
    /// that spans the top counts too, and while `topBarVisible` holds so does a status host's window one level above in
    /// the top strip; `bundleOf` names an owner's process (R3, R4 of SPEC-FURL-2026-11-28-001).
    nonisolated public static func mainMenuBarShown(
        in windows: [WindowFacts], mainDisplay: ScreenRect, menuLevel: Int, macOS26Fallbacks: Bool = false,
        topBarVisible: Bool = false, bundleOf: (Int32) -> String? = { _ in nil }
    ) -> Bool {
        func spansTop(_ bounds: ScreenRect) -> Bool {
            abs(bounds.x - mainDisplay.x) <= 1 && abs(bounds.y - mainDisplay.y) <= 1
                && abs(bounds.width - mainDisplay.width) <= 1
        }
        if windows.contains(where: { $0.owner == "Window Server" && $0.layer == menuLevel && spansTop($0.bounds) }) {
            return true
        }
        guard macOS26Fallbacks else { return false }
        var bundles: [Int32: String?] = [:]
        func hostsStatusItems(_ pid: Int32) -> Bool {
            if bundles[pid] == nil {
                bundles[pid] = bundleOf(pid)
            }
            return bundles[pid].flatMap { $0 }.map(statusHosts.contains) == true
        }
        func barHigh(_ bounds: ScreenRect) -> Bool { bounds.height > 0 && bounds.height <= 50 }
        if windows.contains(where: { window in
            window.layer == menuLevel && spansTop(window.bounds) && barHigh(window.bounds)
                && hostsStatusItems(window.ownerPID)
        }) {
            return true
        }
        guard topBarVisible else { return false }
        return windows.contains { window in
            window.layer == menuLevel + 1 && abs(window.bounds.y - mainDisplay.y) <= 4
                && window.bounds.minX >= mainDisplay.minX - 1 && window.bounds.maxX <= mainDisplay.maxX + 1
                && window.bounds.width > 0 && barHigh(window.bounds) && hostsStatusItems(window.ownerPID)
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
        return Self.menuLevelWindows(
            in: list, ownProcess: getpid(), menuLevel: menuLevel, macOS26Fallbacks: macOS26Fallbacks,
            bundleOf: Self.runningBundle)
    }

    /// The windows of `list` (front to back, as the window list gives it) at `menuLevel`, with their owners: the Window
    /// Server, this process by window number, another process named NookBar, or another app. A window without an owner,
    /// a level or bounds is left out. On macOS 26 alone (`macOS26Fallbacks`), a status host's window that spans the top
    /// counts as the Window Server's, and a status host's windows one level above, a status item each, come as
    /// `.statusBarItem`; `bundleOf` names an owner's process (R3, R4 of SPEC-FURL-2026-11-28-001).
    nonisolated public static func menuLevelWindows(
        in list: [[String: Any]], ownProcess: Int32, menuLevel: Int, macOS26Fallbacks: Bool = false,
        bundleOf: (Int32) -> String? = { _ in nil }
    ) -> [MenuLevelWindow] {
        var bundles: [Int32: String?] = [:]
        func hostsStatusItems(_ pid: Int32?) -> Bool {
            guard let pid else { return false }
            if bundles[pid] == nil {
                bundles[pid] = bundleOf(pid)
            }
            return bundles[pid].flatMap { $0 }.map(statusHosts.contains) == true
        }
        return list.compactMap { window -> MenuLevelWindow? in
            guard let layer = window[kCGWindowLayer as String] as? Int,
                layer == menuLevel || (macOS26Fallbacks && layer == menuLevel + 1),
                let name = window[kCGWindowOwnerName as String] as? String,
                let bounds = window[kCGWindowBounds as String] as? [String: Double]
            else { return nil }
            let rect = ScreenRect(
                x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            let process = window[kCGWindowOwnerPID as String] as? Int32
            let barHigh = rect.height > 0 && rect.height <= 50
            if layer == menuLevel + 1 {
                guard rect.width > 0, barHigh, hostsStatusItems(process) else { return nil }
                return MenuLevelWindow(owner: .statusBarItem, bounds: rect)
            }
            let owner: MenuLevelWindow.Owner
            if name == "Window Server"
                || (macOS26Fallbacks && rect.width >= 600 && barHigh && hostsStatusItems(process))
            {
                owner = .windowServer
            } else if process == ownProcess, let number = window[kCGWindowNumber as String] as? Int {
                owner = .this(window: number)
            } else if name == "NookBar" {
                owner = .otherNookBar
            } else {
                owner = .other
            }
            return MenuLevelWindow(owner: owner, bounds: rect)
        }
    }
}
