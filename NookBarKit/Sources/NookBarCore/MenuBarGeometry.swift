/// What one display reports, in screen points with y growing upwards, as AppKit gives them.
public struct DisplayMetrics: Equatable, Sendable {
    public var frame: ScreenRect
    public var visibleFrame: ScreenRect
    /// `NSScreen.safeAreaInsets.top`: the camera housing's height on a display with a notch, 0 elsewhere.
    public var safeAreaTop: Double
    /// `NSScreen.auxiliaryTopLeftArea` and `auxiliaryTopRightArea`: the strips beside the notch, nil without one.
    public var auxiliaryTopLeftArea: ScreenRect?
    public var auxiliaryTopRightArea: ScreenRect?
    /// The display's UUID (HIDE-09), nil where nobody read it, as for a status item's own window.
    public var key: DisplayKey?
    /// The name macOS gives the display, for Settings only: never logged or copied (DIAG-03).
    public var name: String?

    public init(
        frame: ScreenRect,
        visibleFrame: ScreenRect,
        safeAreaTop: Double = 0,
        auxiliaryTopLeftArea: ScreenRect? = nil,
        auxiliaryTopRightArea: ScreenRect? = nil,
        key: DisplayKey? = nil,
        name: String? = nil
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = auxiliaryTopRightArea
        self.key = key
        self.name = name
    }
}

/// One display's menu bar (finding 4, R1): its rectangle in AppKit's screen points, at the top of the display and as
/// wide, and the x span its notch covers, if any.
public struct MenuBarArea: Equatable, Sendable {
    public var rect: ScreenRect
    public var notch: ClosedRange<Double>?

    public init(rect: ScreenRect, notch: ClosedRange<Double>? = nil) {
        self.rect = rect
        self.notch = notch
    }

    /// Where the secondary bar's top edge goes: `MenuBarGeometry.panelGap` under the menu bar (BAR-10).
    public var secondaryBarTop: Double {
        rect.minY - MenuBarGeometry.panelGap
    }
}

/// The one geometry of the menu bar that hiding, the secondary bar and styling share (HIDE-08, BAR-04, BAR-10, BAR-17).
public enum MenuBarGeometry {
    /// The gap between the menu bar and the secondary bar (BAR-10).
    public static let panelGap = 4.0
    /// How far a panel keeps from every edge of its display (BAR-04, BAR-17).
    public static let panelMargin = 8.0

    /// The one geometry of `display`'s menu bar that hiding, the secondary bar and styling share (finding 4, R1): at the
    /// top of the display and as wide, as tall as the larger of what the visible frame leaves at the top and the notch's
    /// safe area, so that a full-screen app, which hides the bar, still never puts anything under the notch; the notch
    /// is the gap between the strips beside it, when both have width and the left one ends before the right one starts.
    public static func menuBar(on display: DisplayMetrics) -> MenuBarArea {
        let height = max(display.frame.maxY - display.visibleFrame.maxY, display.safeAreaTop, 0)
        let rect = ScreenRect(
            x: display.frame.minX, y: display.frame.maxY - height, width: display.frame.width, height: height)
        guard let left = display.auxiliaryTopLeftArea, let right = display.auxiliaryTopRightArea,
            left.width > 0, right.width > 0, left.maxX < right.minX
        else { return MenuBarArea(rect: rect) }
        return MenuBarArea(rect: rect, notch: left.maxX...right.minX)
    }

    /// The display whose menu bar holds the centre of `frame`, which is in the coordinates of events and Accessibility
    /// (from the main display's top left corner, y growing downwards); the first of `displays` is the main display (R1):
    /// the top `barHeight` of that display, at least `leastBarHeight`, as `menuBarContains(quartz:displays:)` says.
    public static func display(holding frame: ScreenRect, in displays: [DisplayMetrics]) -> DisplayMetrics? {
        guard let main = displays.first, frame.isFinite else { return nil }
        let x = frame.midX
        let y = main.frame.maxY - frame.midY
        guard
            let display = displays.first(where: {
                x >= $0.frame.minX && x < $0.frame.maxX && y >= $0.frame.minY && y <= $0.frame.maxY
            }),
            y >= display.frame.maxY - max(barHeight(of: display), leastBarHeight)
        else { return nil }
        return display
    }

    /// Whether a display of `displays` has a notch as `menuBar(on:)` finds it, for Copy Diagnostics (R7).
    public static func hasNotch(_ displays: [DisplayMetrics]) -> Bool {
        displays.contains { menuBar(on: $0).notch != nil }
    }

    /// The menu bar's height (`menuBar(on:)`).
    public static func barHeight(of display: DisplayMetrics) -> Double {
        menuBar(on: display).rect.height
    }

    /// The x range the notch covers (`menuBar(on:)`), or nil on a display without one.
    public static func notchSpan(of display: DisplayMetrics) -> ClosedRange<Double>? {
        menuBar(on: display).notch
    }

    /// Where the secondary bar's top edge goes: under the menu bar, `panelGap` below it (`menuBar(on:)`).
    public static func secondaryBarTop(on display: DisplayMetrics) -> Double {
        menuBar(on: display).secondaryBarTop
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
    /// An extension's length while its zone shows with the Arrow gap (R2 of SPEC-FURL-2026-11-19-002).
    public static let arrow = 9.0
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

    /// The longest item the bar of a display `width` points wide keeps in a collapsed pair, its ceiling rounded down to
    /// 10 pt (R1 of SPEC-FURL-2026-11-22-002): 700 pt on 1512 pt, where macOS kept 700/700 and dropped 750/750 (finding
    /// 38) and kept the 1200/700 pair in G11 runs 7 and 8.
    public static func kept(forWidth width: Double) -> Double {
        (ceiling(forWidth: width) / 10).rounded(.down) * 10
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
        lowered(DividerLength.starting(forWidth: width), forWidth: width)
    }

    /// The spanning pair's divider while the widest display is `width` points wide: its ceiling in whole points, lowered
    /// as that width has been (R1 of SPEC-FURL-2026-11-22-002).
    public func dividerLength(forWidth width: Double) -> Double {
        lowered(DividerLength.ceiling(forWidth: width).rounded(.down), forWidth: width)
    }

    /// The spanning pair's extension while the narrowest display is `width` points wide: the length its bar keeps,
    /// lowered as that width has been (R1 of SPEC-FURL-2026-11-22-002).
    public func extensionLength(forWidth width: Double) -> Double {
        lowered(DividerLength.kept(forWidth: width), forWidth: width)
    }

    /// `length` lowered once for each lowering `width` has had.
    private func lowered(_ length: Double, forWidth width: Double) -> Double {
        var length = length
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

    /// The pair NookBar collapses with while displays `widths` points wide are connected (R1 of SPEC-FURL-2026-11-22-002,
    /// ADR-FURL-2026-11-22-001). With widths that differ, to the whole point, the spanning pair: the divider at the widest
    /// display's ceiling and the extension at the length the narrowest display's bar keeps, 1200 and 700 pt for displays
    /// 2560 and 1512 pt wide. It hid the items on both bars with no MenuBarAgent « on either, whichever display was in
    /// use, in G11 runs 7 and 8. With one width, both items at its working length, as before. Widths that are not
    /// positive numbers are left out; with none left, the pair is `measuredWidth`'s.
    public func pair(forWidths widths: [Double]) -> CollapsedPair {
        let usable = widths.filter { $0.isFinite && $0 > 0 }
        guard let narrowest = usable.min(), let widest = usable.max() else {
            return .even(length(forWidth: DividerLength.measuredWidth), width: DividerLength.measuredWidth)
        }
        guard narrowest.rounded() < widest.rounded() else {
            return .even(length(forWidth: widest), width: widest)
        }
        return CollapsedPair(
            dividerLength: dividerLength(forWidth: widest), extensionLength: extensionLength(forWidth: narrowest),
            narrowestWidth: narrowest, widestWidth: widest)
    }

    /// Widths keyed to whole points, a width that is not a positive number as `measuredWidth`.
    private static func key(_ width: Double) -> Double {
        width.isFinite && width > 0 ? width.rounded() : DividerLength.measuredWidth
    }
}

/// The lengths a collapsed zone's divider and extension take (R1 of SPEC-FURL-2026-11-20-001 and of
/// SPEC-FURL-2026-11-22-002, ADR-FURL-2026-11-22-001): one length for both with one display, or else the spanning pair.
/// Every display's menu bar lays out an item's one length in its own room: the spanning pair's extension, short enough
/// for the narrowest display's bar to keep, fits against the icon, and its divider, at the widest display's ceiling,
/// takes the items on its left out of view on every bar, so the lengths go by role, never by where an item sits.
public struct CollapsedPair: Equatable, Sendable {
    public var dividerLength: Double
    public var extensionLength: Double
    /// The narrowest and widest display widths the lengths were taken for.
    public var narrowestWidth: Double
    public var widestWidth: Double

    public init(dividerLength: Double, extensionLength: Double, narrowestWidth: Double, widestWidth: Double) {
        self.dividerLength = dividerLength
        self.extensionLength = extensionLength
        self.narrowestWidth = narrowestWidth
        self.widestWidth = widestWidth
    }

    /// One length for both items, taken for a display `width` points wide.
    public static func even(_ length: Double, width: Double) -> CollapsedPair {
        CollapsedPair(dividerLength: length, extensionLength: length, narrowestWidth: width, widestWidth: width)
    }

    /// Whether the divider and the extension differ in length.
    public var isUneven: Bool { dividerLength != extensionLength }

    /// How the log and Copy Diagnostics name the pair (R5 of SPEC-FURL-2026-11-20-001), with `windowsWidth` the width of
    /// the display NookBar's windows are on: an even pair in the words it always had, an uneven one with both lengths
    /// and the widths they were taken for.
    public func logText(windowsWidth: Double) -> String {
        guard isUneven else {
            return "collapsed length \(Int(dividerLength)) pt on a \(Int(windowsWidth)) pt main display"
        }
        return "collapsed lengths: divider \(Int(dividerLength)) pt, extension \(Int(extensionLength)) pt, "
            + "for displays \(Int(narrowestWidth)) to \(Int(widestWidth)) pt wide; "
            + "windows on a \(Int(windowsWidth)) pt display"
    }

    /// The width whose lowering a drop spends while NookBar's windows are on a display `windows` points wide (R3): the
    /// narrowest width while they are on the narrowest display, otherwise the widest.
    public func servingWidth(windows: Double) -> Double {
        windows.isFinite && windows.rounded() <= narrowestWidth.rounded() ? narrowestWidth : widestWidth
    }

    /// The item length `width` gives this pair (D3 of SPEC-FURL-2026-11-22-002): the extension's for the narrowest width
    /// of an uneven pair, otherwise the divider's.
    public func length(servingWidth width: Double) -> Double {
        isUneven && width.rounded() == narrowestWidth.rounded() ? extensionLength : dividerLength
    }
}
