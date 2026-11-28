import Foundation

/// One on-screen window at the menu bar's level, as the window list gives it front to back with no permission: who owns
/// it and its bounds, in the coordinates of the window list (from the main display's top left corner, y growing
/// downwards), never its name (R2, R9 of slice 11).
public struct MenuLevelWindow: Equatable, Sendable {
    public enum Owner: Equatable, Sendable {
        /// The Window Server, which draws each display's menu bar on macOS 27 (finding 2).
        case windowServer
        /// One of this copy's windows, by its window number.
        case this(window: Int)
        /// A window of another process named NookBar.
        case otherNookBar
        /// A status-item window one level above the menu bar, of Control Center (which hosts every status item, NookBar's
        /// own too, since macOS 26, ADR-FURL-2026-11-28-001) or SystemUIServer; listed on macOS 26 alone.
        case statusBarItem
        case other
    }

    public var owner: Owner
    public var bounds: ScreenRect

    public init(owner: Owner, bounds: ScreenRect) {
        self.owner = owner
        self.bounds = bounds
    }
}

/// Whether a display's menu bar is on screen, as the window list shows it (R9 of slice 11).
public enum MenuBarPresence: Equatable, Sendable {
    /// The Window Server's menu bar window of that display, with its bounds in the window list's coordinates.
    case shown(ScreenRect)
    case hidden
    /// The window list could not be read.
    case unknown

    /// For each of `displays` (the main display first), whether its menu bar shows: a window of the Window Server at the
    /// menu level that starts at the display's top left corner and spans its width, give or take a point; the frontmost
    /// such window counts (R9). Without one, a status-item window in the strip of a display that keeps room for a bar
    /// counts too, which only macOS 26's lists hold (ADR-FURL-2026-11-26-006, not measured on a macOS 26 Mac yet).
    public static func read(_ windows: [MenuLevelWindow]?, displays: [DisplayMetrics]) -> [MenuBarPresence] {
        guard let windows else { return displays.map { _ in .unknown } }
        guard let main = displays.first else { return [] }
        return displays.map { display in
            let bounds = StyleGeometry.listBounds(of: display, main: main)
            if let bar = menuBarWindow(in: windows, on: bounds) {
                return .shown(windows[bar].bounds)
            }
            if StyleGeometry.paints(on: display), statusBarItemWindow(in: windows, on: bounds) != nil {
                let barHeight = MenuBarGeometry.menuBar(on: display).rect.height
                return .shown(ScreenRect(x: bounds.x, y: bounds.y, width: bounds.width, height: barHeight))
            }
            return .hidden
        }
    }

    /// Whether this copy's window `window` sits behind the menu bar window of the display whose list bounds are
    /// `display` (R2): nil when either is not in `windows`.
    public static func isBehindMenuBar(window: Int, display: ScreenRect, in windows: [MenuLevelWindow]) -> Bool? {
        guard let bar = menuBarWindow(in: windows, on: display) ?? statusBarItemWindow(in: windows, on: display),
            let overlay = windows.firstIndex(where: { $0.owner == .this(window: window) })
        else { return nil }
        return overlay > bar
    }

    /// The index of the frontmost Window Server window at the menu level on the display whose list bounds are `display`.
    static func menuBarWindow(in windows: [MenuLevelWindow], on display: ScreenRect) -> Int? {
        windows.firstIndex { window in
            window.owner == .windowServer && abs(window.bounds.x - display.x) <= 1
                && abs(window.bounds.y - display.y) <= 1 && abs(window.bounds.width - display.width) <= 1
                && window.bounds.height > 0
        }
    }

    /// Fallback on macOS 26 Tahoe when the transparent menu bar omits a full-width level-24 window while Control Center
    /// or SystemUIServer hosts level-25 status items in the display's top strip (`R2`).
    static func statusBarItemWindow(in windows: [MenuLevelWindow], on display: ScreenRect) -> Int? {
        windows.firstIndex { window in
            window.owner == .statusBarItem && abs(window.bounds.y - display.y) <= 4
                && window.bounds.minX >= display.minX - 1 && window.bounds.maxX <= display.maxX + 1
                && window.bounds.width > 0 && window.bounds.height > 0 && window.bounds.height <= 50
        }
    }

    /// How many windows of processes named NookBar, this one included, are at the menu level (R7.a, R7.d).
    public static func nookBarWindows(in windows: [MenuLevelWindow]?) -> Int {
        (windows ?? []).count { window in
            if case .this = window.owner { return true }
            return window.owner == .otherNookBar
        }
    }
}

/// Where a display's style overlay goes (R1, R3.f of slice 11).
public enum StyleGeometry {
    /// How much taller than `MenuBarGeometry`'s bar the Window Server's menu bar window may be for the overlay to cover
    /// it: 33 pt on a display with a notch, against 32 (finding 2, Q1).
    public static let tallerBarAllowance = 2.0

    /// `display`'s frame in the window list's coordinates: from the main display's top left corner, y downwards.
    public static func listBounds(of display: DisplayMetrics, main: DisplayMetrics) -> ScreenRect {
        ScreenRect(
            x: display.frame.minX, y: main.frame.maxY - display.frame.maxY, width: display.frame.width,
            height: display.frame.height)
    }

    /// Whether `display` gets an overlay at all: only while its visible frame leaves the menu bar at least
    /// `MenuBarGeometry.leastBarHeight` at the top. A bar set to hide itself leaves none, even on a display with a notch,
    /// whose safe area keeps `MenuBarGeometry`'s bar at 32 pt: no check follows the bar as it slides away, so an overlay
    /// there could stay over an app (R1.d, Q2).
    public static func paints(on display: DisplayMetrics) -> Bool {
        display.frame.maxY - display.visibleFrame.maxY >= MenuBarGeometry.leastBarHeight
    }

    /// The bar the overlay paints, in AppKit's screen points: `MenuBarGeometry`'s rectangle, down to the bottom of the
    /// Window Server's menu bar window when that window, in the window list's coordinates, is taller by at most
    /// `tallerBarAllowance` (R1.b, R1.c).
    public static func barRect(on display: DisplayMetrics, menuBarWindow: ScreenRect?) -> ScreenRect {
        let bar = MenuBarGeometry.menuBar(on: display).rect
        guard let window = menuBarWindow, window.height.isFinite, window.height > bar.height,
            window.height - bar.height <= tallerBarAllowance
        else { return bar }
        return ScreenRect(x: bar.x, y: display.frame.maxY - window.height, width: bar.width, height: window.height)
    }

    /// The overlay's frame: the bar, and `StyleShadow.extent` more below it while the shadow is on (R3.f).
    public static func overlayFrame(on display: DisplayMetrics, menuBarWindow: ScreenRect?, shadow: Bool) -> ScreenRect
    {
        let bar = barRect(on: display, menuBarWindow: menuBarWindow)
        guard shadow else { return bar }
        return ScreenRect(
            x: bar.x, y: bar.y - StyleShadow.extent, width: bar.width, height: bar.height + StyleShadow.extent)
    }
}
