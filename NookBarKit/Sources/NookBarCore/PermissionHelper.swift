/// System Settings as NookBar's permission helper sees it (PERM-11): whether it runs, whether it is the frontmost app,
/// and the frame of its main window on screen, in AppKit's screen coordinates (y growing upwards). The adapter reads
/// the running apps and the window list's owners, levels and bounds, never a window's name or picture, so it needs no
/// Screen Recording (INV3 of SPEC-FURL-2026-11-16-001).
public struct SystemSettingsPresence: Equatable, Sendable {
    public var isRunning: Bool
    public var isFrontmost: Bool
    public var window: ScreenRect?

    /// System Settings is not running.
    public static let notRunning = SystemSettingsPresence(isRunning: false, isFrontmost: false, window: nil)

    public init(isRunning: Bool, isFrontmost: Bool, window: ScreenRect?) {
        self.isRunning = isRunning
        self.isFrontmost = isFrontmost
        self.window = window
    }
}

/// Where NookBar's permission helper sits (PERM-11, R5 of SPEC-FURL-2026-11-16-001): on the right of System Settings'
/// window, `gap` away with the top edges level, or on its left when the right side has no room, and always
/// `MenuBarGeometry.panelMargin` inside the visible frame of the display that holds the window's centre.
public enum PermissionHelperPlacement {
    /// The gap between System Settings' window and the helper, in points.
    public static let gap = 12.0

    /// The helper's frame, in AppKit's screen coordinates, for a panel of `width` × `height` beside `window`; `displays`
    /// lists the main display first, which takes a window whose centre is on none of them.
    public static func frame(
        width: Double, height: Double, beside window: ScreenRect, displays: [DisplayMetrics]
    ) -> ScreenRect {
        let margin = MenuBarGeometry.panelMargin
        let visible = display(holding: window, in: displays)?.visibleFrame
        var x = window.maxX + gap
        if let visible, x + width > visible.maxX - margin {
            let left = window.minX - gap - width
            if left >= visible.minX + margin {
                x = left
            }
        }
        let panel = ScreenRect(x: x, y: window.maxY - height, width: width, height: height)
        guard let visible else { return panel }
        return MenuBarGeometry.place(panel, in: visible)
    }

    /// The display whose frame holds `window`'s centre, or the first one.
    static func display(holding window: ScreenRect, in displays: [DisplayMetrics]) -> DisplayMetrics? {
        displays.first { display in
            window.midX >= display.frame.minX && window.midX < display.frame.maxX
                && window.midY >= display.frame.minY && window.midY < display.frame.maxY
        } ?? displays.first
    }
}
