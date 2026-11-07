/// What one display reports, in screen points with y growing upwards, as AppKit gives them.
public struct DisplayMetrics: Equatable, Sendable {
    public var frame: ScreenRect
    public var visibleFrame: ScreenRect
    /// `NSScreen.safeAreaInsets.top`: the camera housing's height on a display with a notch, 0 elsewhere.
    public var safeAreaTop: Double
    /// `NSScreen.auxiliaryTopLeftArea` and `auxiliaryTopRightArea`: the strips beside the notch, nil without one.
    public var auxiliaryTopLeftArea: ScreenRect?
    public var auxiliaryTopRightArea: ScreenRect?

    public init(
        frame: ScreenRect,
        visibleFrame: ScreenRect,
        safeAreaTop: Double = 0,
        auxiliaryTopLeftArea: ScreenRect? = nil,
        auxiliaryTopRightArea: ScreenRect? = nil
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = auxiliaryTopRightArea
    }
}

/// The one geometry of the menu bar that hiding, the secondary bar and styling share (HIDE-08, BAR-04, BAR-10, BAR-17).
public enum MenuBarGeometry {
    /// The gap between the menu bar and the secondary bar (BAR-10).
    public static let panelGap = 4.0
    /// How far a panel keeps from every edge of its display (BAR-04, BAR-17).
    public static let panelMargin = 8.0

    /// The menu bar's height: the larger of what the visible frame leaves at the top and the notch's safe area, so
    /// that a full-screen app, which hides the bar, still never puts anything under the notch.
    public static func barHeight(of display: DisplayMetrics) -> Double {
        max(display.frame.maxY - display.visibleFrame.maxY, display.safeAreaTop, 0)
    }

    /// The x range the notch covers: the gap between the strips beside it, or nil on a display without one.
    public static func notchSpan(of display: DisplayMetrics) -> ClosedRange<Double>? {
        guard let left = display.auxiliaryTopLeftArea, let right = display.auxiliaryTopRightArea,
            left.width > 0, right.width > 0, left.maxX < right.minX
        else { return nil }
        return left.maxX...right.minX
    }

    /// Where the secondary bar's top edge goes: under the menu bar, `panelGap` below it.
    public static func secondaryBarTop(on display: DisplayMetrics) -> Double {
        display.frame.maxY - barHeight(of: display) - panelGap
    }

    /// `panel` moved and narrowed as little as needed to stay `panelMargin` inside `display`.
    public static func place(_ panel: ScreenRect, in display: ScreenRect) -> ScreenRect {
        func clamp(_ value: Double, from low: Double, to high: Double) -> Double {
            min(max(value, low), max(low, high))
        }
        let width = min(panel.width, max(display.width - 2 * panelMargin, 0))
        let height = min(panel.height, max(display.height - 2 * panelMargin, 0))
        return ScreenRect(
            x: clamp(panel.x, from: display.minX + panelMargin, to: display.maxX - panelMargin - width),
            y: clamp(panel.y, from: display.minY + panelMargin, to: display.maxY - panelMargin - height),
            width: width,
            height: height
        )
    }
}

/// How long NookBar's dividers may grow (HIDE-31).
public enum DividerLength {
    /// The longest divider that still pushed the items on its left on macOS 27.2: macOS drops a longer one and the
    /// items come back (S0, G1, on a 2560 pt display).
    public static let maximum = 1200.0
    /// A divider's length while its zone shows.
    public static let shown = 1.0

    /// `requested`, but never longer than `maximum`; a length that is not a positive number becomes `shown`.
    public static func limited(_ requested: Double) -> Double {
        guard requested.isFinite, requested > 0 else { return requested == .infinity ? maximum : shown }
        return min(requested, maximum)
    }
}
