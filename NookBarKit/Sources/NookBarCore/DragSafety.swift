/// Why NookBar does not start a drag now (HIDE-24).
public enum DragBlock: String, CaseIterable, Sendable {
    /// macOS's Zoom is on, so the screen may not show where the pointer goes.
    case zoom
    /// The main display's menu bar window is off screen, as under a full-screen video; on macOS 27.2 Mission Control
    /// leaves it on screen (finding 24).
    case menuBarHidden = "menu-bar-hidden"
    /// Mission Control covers a display: a window of WindowManager at its level, or of the Dock above its own, over it
    /// (ADR-FURL-2026-11-13-001).
    case missionControl = "mission-control"
    /// Spotlight shows a window: Spotlight's own on macOS 26, or the field Siri AI draws on macOS 27.2 (finding 35).
    case spotlight
    /// The active Space changed less than `DragSafety.spaceSettle` ago.
    case spaceChanging = "space-changing"
    /// A menu is open: a window at the pop-up menu level (S0, G4).
    case menuOpen = "menu-open"
    /// The left button is down, or the pointer moved less than `DragSafety.mouseStill` ago: someone uses the mouse.
    case mouseInUse = "mouse-in-use"

    /// Whether NookBar waits for it to pass, up to `DragSafety.waitLimit`, before it refuses.
    public var passes: Bool {
        self == .menuOpen || self == .mouseInUse
    }
}

/// One on-screen window, as far as the drag check needs it: the bundle of its owner, its level and its bounds in the
/// coordinates of events, never its name.
public struct OwnedWindow: Equatable, Sendable {
    public var bundleIdentifier: String?
    public var layer: Int
    public var bounds: ScreenRect

    public init(bundleIdentifier: String?, layer: Int, bounds: ScreenRect) {
        self.bundleIdentifier = bundleIdentifier
        self.layer = layer
        self.bounds = bounds
    }
}

/// What the drag check reads just before a drag (HIDE-24).
public struct DragConditions: Sendable {
    public var zoomOn: Bool
    public var mainMenuBarOnScreen: Bool
    public var windows: [OwnedWindow]
    /// Each display's bounds, in the coordinates of `windows`.
    public var displays: [ScreenRect]
    public var menuOpen: Bool
    public var mouseButtonDown: Bool
    /// How long ago the pointer last moved.
    public var sinceMouseMoved: Duration
    /// How long ago the active Space changed; nil when it has not since NookBar started.
    public var sinceSpaceChange: Duration?

    public init(
        zoomOn: Bool = false, mainMenuBarOnScreen: Bool = true, windows: [OwnedWindow] = [],
        displays: [ScreenRect] = [], menuOpen: Bool = false, mouseButtonDown: Bool = false,
        sinceMouseMoved: Duration = .seconds(60), sinceSpaceChange: Duration? = nil
    ) {
        self.zoomOn = zoomOn
        self.mainMenuBarOnScreen = mainMenuBarOnScreen
        self.windows = windows
        self.displays = displays
        self.menuOpen = menuOpen
        self.mouseButtonDown = mouseButtonDown
        self.sinceMouseMoved = sinceMouseMoved
        self.sinceSpaceChange = sinceSpaceChange
    }
}

/// Whether a drag may start now (HIDE-24): the first block that applies, in `DragBlock`'s order, or nil.
public enum DragSafety {
    /// The Dock's own level (`kCGDockWindowLevel`): on macOS 27.2 at idle the Dock keeps a window there that spans the
    /// whole display (finding 24), so only a Dock window above it counts.
    public static let dockLevel = 20
    /// The level of the window WindowManager draws Mission Control in over a display on macOS 27.2
    /// (`kCGUtilityWindowLevel`, finding 24): a WindowManager window at it or above counts.
    public static let missionControlLevel = 19
    /// The share of a display such a window must cover to count as Mission Control.
    public static let missionControlCover = 0.9
    public static let spaceSettle: Duration = .seconds(1)
    public static let mouseStill: Duration = .milliseconds(300)
    /// How long NookBar waits for a block that passes, a menu or the mouse, before it refuses.
    public static let waitLimit: Duration = .seconds(2)
    public static let dockBundle = "com.apple.dock"
    public static let windowManagerBundle = "com.apple.WindowManager"
    public static let spotlightBundle = "com.apple.Spotlight"
    /// Siri AI.app, which draws the ⌘-Space field on macOS 27.2, where no Spotlight process runs (finding 35).
    public static let siriBundle = "com.apple.campo"
    /// The layer of Siri AI's window that is the Spotlight field on macOS 27.2: its other window sits at layer 0.
    public static let spotlightLevel = 23

    public static func block(_ conditions: DragConditions) -> DragBlock? {
        if conditions.zoomOn {
            return .zoom
        }
        if !conditions.mainMenuBarOnScreen {
            return .menuBarHidden
        }
        if missionControlOpen(windows: conditions.windows, displays: conditions.displays) {
            return .missionControl
        }
        if spotlightOpen(windows: conditions.windows) {
            return .spotlight
        }
        if let since = conditions.sinceSpaceChange, since < spaceSettle {
            return .spaceChanging
        }
        if conditions.menuOpen {
            return .menuOpen
        }
        if conditions.mouseButtonDown || conditions.sinceMouseMoved < mouseStill {
            return .mouseInUse
        }
        return nil
    }

    /// Whether a window of WindowManager at `missionControlLevel` or above, as Mission Control on macOS 27.2, or of the
    /// Dock above `dockLevel`, covers at least `missionControlCover` of a display (ADR-FURL-2026-11-13-001).
    public static func missionControlOpen(windows: [OwnedWindow], displays: [ScreenRect]) -> Bool {
        windows.contains { window in
            let drawsMissionControl =
                (window.bundleIdentifier == windowManagerBundle && window.layer >= missionControlLevel)
                || (window.bundleIdentifier == dockBundle && window.layer > dockLevel)
            return drawsMissionControl
                && displays.contains { display in
                    let area = display.width * display.height
                    return area > 0 && overlap(window.bounds, display) >= missionControlCover * area
                }
        }
    }

    /// Whether Spotlight shows a window with some area: any window of Spotlight, as on macOS 26, or Siri AI's window at
    /// `spotlightLevel`, the field it draws on macOS 27.2 at 2500 × 1410 first and then 640 × 57 (finding 35).
    public static func spotlightOpen(windows: [OwnedWindow]) -> Bool {
        windows.contains { window in
            let drawsSpotlight =
                window.bundleIdentifier == spotlightBundle
                || (window.bundleIdentifier == siriBundle && window.layer == spotlightLevel)
            return drawsSpotlight && window.bounds.width > 0 && window.bounds.height > 0
        }
    }

    private static func overlap(_ first: ScreenRect, _ second: ScreenRect) -> Double {
        let width = min(first.maxX, second.maxX) - max(first.minX, second.minX)
        let height = min(first.maxY, second.maxY) - max(first.minY, second.minY)
        return width > 0 && height > 0 ? width * height : 0
    }
}
