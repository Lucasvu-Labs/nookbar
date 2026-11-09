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

    /// The least height NookBar counts as the menu bar, so that a bar macOS hides until the pointer comes still counts.
    public static let leastBarHeight = 24.0

    /// Whether the point at `x`, `y` (screen points, y growing upwards) is on the menu bar of the display it is on: in
    /// the top `barHeight` of that display, at least `leastBarHeight` (HIDE-04).
    public static func menuBarContains(x: Double, y: Double, displays: [DisplayMetrics]) -> Bool {
        guard
            let display = displays.first(where: {
                x >= $0.frame.minX && x < $0.frame.maxX && y >= $0.frame.minY && y <= $0.frame.maxY
            })
        else { return false }
        return y >= display.frame.maxY - max(barHeight(of: display), leastBarHeight)
    }

    /// Whether `point`, in the coordinates of events and Accessibility (from the main display's top left corner, y growing
    /// downwards), is on a display's menu bar, as `menuBarContains(x:y:displays:)` says; the first of `displays` is the
    /// main display (R7).
    public static func menuBarContains(quartz point: ScreenPoint, displays: [DisplayMetrics]) -> Bool {
        guard let main = displays.first else { return false }
        return menuBarContains(x: point.x, y: main.frame.maxY - point.y, displays: displays)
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
    /// The width of the display S0 measured `maximum` on.
    public static let measuredWidth = 2560.0
    /// A divider's length while its zone shows.
    public static let shown = 1.0
    /// A divider's length while its zone shows with its line (HIDE-10).
    public static let lined = 9.0
    /// The share of the ceiling a collapsed zone starts at, and the share each lowering keeps (R3).
    public static let share = 0.9
    /// How many times a session lowers the length for one width of main display before it stops collapsing (R3).
    public static let maximumLowerings = 5

    /// `requested`, but never longer than `maximum`; a length that is not a positive number becomes `shown`.
    public static func limited(_ requested: Double) -> Double {
        guard requested.isFinite, requested > 0 else { return requested == .infinity ? maximum : shown }
        return min(requested, maximum)
    }

    /// The longest length NookBar sets on a main display `width` points wide: `maximum` scaled to the width, and never
    /// more than `maximum`. A width that is not a positive number counts as `measuredWidth`.
    public static func ceiling(forWidth width: Double) -> Double {
        let width = width.isFinite && width > 0 ? width : measuredWidth
        return min(maximum, maximum * width / measuredWidth)
    }

    /// The length a collapsed zone starts at on a main display `width` points wide: `share` of the ceiling, rounded
    /// down.
    public static func starting(forWidth width: Double) -> Double {
        (ceiling(forWidth: width) * share).rounded(.down)
    }

    /// `length` after one lowering: `share` of it, rounded down.
    public static func lowered(_ length: Double) -> Double {
        (length * share).rounded(.down)
    }
}

/// The length NookBar collapses its zones with on each width of main display, this session only (R3): it starts at
/// `DividerLength.starting(forWidth:)` and drops to `DividerLength.lowered(_:)` each time AppKit shows a long item
/// dropped, at most `DividerLength.maximumLowerings` times.
public struct CollapsedLength: Equatable, Sendable {
    private var lowerings: [Double: Int] = [:]
    private var exhausted: Set<Double> = []

    public init() {}

    /// The length to collapse with on a main display `width` points wide.
    public func length(forWidth width: Double) -> Double {
        var length = DividerLength.starting(forWidth: width)
        for _ in 0..<(lowerings[Self.key(width)] ?? 0) {
            length = DividerLength.lowered(length)
        }
        return length
    }

    /// Whether the lowerings for `width` have run out, so that NookBar stops collapsing on it.
    public func isExhausted(forWidth width: Double) -> Bool {
        exhausted.contains(Self.key(width))
    }

    /// Lowers the length for `width` after AppKit showed an item dropped; false when the lowerings had run out.
    public mutating func noteDropped(forWidth width: Double) -> Bool {
        let key = Self.key(width)
        let done = lowerings[key] ?? 0
        guard done < DividerLength.maximumLowerings else {
            exhausted.insert(key)
            return false
        }
        lowerings[key] = done + 1
        return true
    }

    /// Widths keyed to whole points, a width that is not a positive number as `measuredWidth`.
    private static func key(_ width: Double) -> Double {
        width.isFinite && width > 0 ? width.rounded() : DividerLength.measuredWidth
    }
}
