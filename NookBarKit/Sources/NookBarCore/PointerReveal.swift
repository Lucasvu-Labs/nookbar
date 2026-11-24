import Foundation

/// Showing Hidden from the pointer (HIDE-03, R10): the empty stretch is the item in view of a pair NookBar collapsed,
/// whose frame AppKit gives without a permission; hover, a click or a scroll there shows or hides the zones as a click
/// on the icon does.
public enum PointerReveal {
    /// The hover delay, in milliseconds: 300 by default, from 100 to 2000.
    public static let defaultDelay = 300
    public static let delays = 100...2000
    /// A scroll that counted holds off the next ones for this long (R10.b).
    public static let scrollPause: Duration = .milliseconds(400)

    /// What the pointer asks for.
    public enum Action: Equatable, Sendable {
        case show
        case hide
    }

    /// `delay` kept within `delays`, as a hand-edited file may hold anything.
    public static func clamped(_ delay: Int) -> Int {
        min(max(delay, delays.lowerBound), delays.upperBound)
    }

    /// The empty stretch of each collapsed zone, in the coordinates of AppKit's screens: the frames of the zone's
    /// divider and extension that AppKit draws on the main display, joined; a zone that shows has none.
    public enum RevealKind: Equatable, Sendable {
        case reveal(Zone)
        case collapse(clickRect: ScreenRect?)
    }

    public struct Stretch: Equatable, Sendable {
        public var kind: RevealKind
        public var rect: ScreenRect

        public init(kind: RevealKind, rect: ScreenRect) {
            self.kind = kind
            self.rect = rect
        }
    }

    public static func stretches(
        frames: [ControlItem: ControlFrame], visibility: ZoneVisibility, display: DisplayMetrics,
        menusEnd: Double? = nil, alwaysHiddenEmpty: Bool = false, mainDisplay: DisplayMetrics? = nil
    ) -> [Zone: ScreenRect] {
        var found: [Zone: ScreenRect] = [:]
        for stretch in targets(
            frames: frames, visibility: visibility, display: display, menusEnd: menusEnd,
            alwaysHiddenEmpty: alwaysHiddenEmpty, mainDisplay: mainDisplay)
        {
            if case .reveal(let zone) = stretch.kind {
                found[zone] = stretch.rect
            }
        }
        return found
    }

    /// The zone whose stretch holds the point (x, y), in AppKit's screen coordinates, within the main display's menu
    /// bar; nil elsewhere, as over another app's item or the app menus (R10.c).
    public static func zone(atX x: Double, y: Double, in stretches: [Zone: ScreenRect], display: DisplayMetrics)
        -> Zone?
    {
        let barBottom = display.frame.maxY - max(MenuBarGeometry.barHeight(of: display), MenuBarGeometry.leastBarHeight)
        guard y >= barBottom, y <= display.frame.maxY else { return nil }
        return stretches.first { _, rect in x >= rect.minX && x < rect.maxX }?.key
    }

    /// Empty reveal and collapse stretches in AppKit screen coordinates on `display` (R2).
    public static func targets(
        frames: [ControlItem: ControlFrame], visibility: ZoneVisibility, display: DisplayMetrics,
        menusEnd: Double? = nil, alwaysHiddenEmpty: Bool = false, alwaysHiddenHoldsItems: Bool? = nil,
        mainDisplay: DisplayMetrics? = nil
    ) -> [Stretch] {
        let barArea = MenuBarGeometry.menuBar(on: display)
        let barHeight = max(barArea.rect.height, MenuBarGeometry.leastBarHeight)
        let barY = display.frame.maxY - barHeight
        let notchRight = barArea.notch?.upperBound
        let drawnOnDisplay = frames.compactMap { control, frame -> (ControlItem, ScreenRect)? in
            guard frame.drawn, frame.visible, frame.frame.width > 0,
                frame.frame.maxX > display.frame.minX, frame.frame.minX < display.frame.maxX,
                frame.frame.maxY > barY, frame.frame.minY < display.frame.maxY
            else { return nil }
            return (control, frame.frame)
        }
        let hasLocalFrames = !drawnOnDisplay.isEmpty
        let validMenusEnd = menusEnd.flatMap { ($0 >= display.frame.minX && $0 <= display.frame.maxX) ? $0 : nil }
        let leftEdge: Double
        if let validMenusEnd {
            leftEdge = max(validMenusEnd + 4.0, notchRight ?? display.frame.minX)
        } else if hasLocalFrames {
            // With Hidden collapsed the stretch starts at the leftmost of Hidden's own items in view: its extension,
            // and the filler on its left (R8 of SPEC-FURL-2026-11-24-004).
            let fallbackFrames =
                visibility.isShown(.hidden)
                ? drawnOnDisplay.map(\.1.minX)
                : drawnOnDisplay.filter { $0.0.zone == .hidden }.map(\.1.minX)
            guard let firstLeft = fallbackFrames.min() ?? drawnOnDisplay.map(\.1.minX).min() else { return [] }
            leftEdge = max(firstLeft, notchRight ?? display.frame.minX)
        } else {
            leftEdge = notchRight ?? (display.frame.minX + display.frame.width * 0.35)
        }

        let rightEdge: Double
        if hasLocalFrames {
            if let icon = drawnOnDisplay.first(where: { $0.0 == .icon })?.1 {
                rightEdge = icon.minX
            } else if let maxFrame = drawnOnDisplay.map(\.1.maxX).max() {
                rightEdge = maxFrame
            } else {
                return []
            }
        } else {
            let validAnchorMinX: (ControlItem) -> Double? = { control in
                guard let frame = frames[control], frame.drawn, frame.visible, frame.frame.width > 0 else {
                    return nil
                }
                return frame.frame.minX
            }
            let mainAnchor = validAnchorMinX(.icon) ?? validAnchorMinX(.hiddenExtension)
            let reserved: Double
            if let main = mainDisplay ?? (frames.isEmpty ? nil : display), let bound = mainAnchor,
                bound >= main.frame.minX, bound <= main.frame.maxX
            {
                reserved = max(180.0, main.frame.maxX - bound)
            } else {
                reserved = 240.0
            }
            rightEdge = display.frame.maxX - reserved
        }
        guard rightEdge > leftEdge else { return [] }

        if !visibility.isShown(.hidden) {
            return [
                Stretch(
                    kind: .reveal(.hidden),
                    rect: ScreenRect(x: leftEdge, y: barY, width: rightEdge - leftEdge, height: barHeight))
            ]
        }

        // A click left of NookBar's items hides Hidden only while no item of Always hidden shows there: Always hidden is
        // collapsed with its long pair, or holds nothing. Compact Always hidden may show items it does not count (R3.i of
        // SPEC-FURL-2026-11-21-001); with `alwaysHiddenHoldsItems` unknown, an empty Always hidden holds nothing.
        let holdsItems = alwaysHiddenHoldsItems ?? !alwaysHiddenEmpty
        let allowsClickCollapse = (!visibility.isShown(.alwaysHidden) && !alwaysHiddenEmpty) || !holdsItems
        let clickBound: Double?
        if allowsClickCollapse {
            if hasLocalFrames {
                let firstControl = drawnOnDisplay.map(\.1.minX).min() ?? rightEdge
                clickBound = firstControl > leftEdge ? min(firstControl, rightEdge) : nil
            } else {
                clickBound = rightEdge
            }
        } else {
            clickBound = nil
        }

        var result: [Stretch] = []
        if let clickBound, clickBound > leftEdge {
            let rect = ScreenRect(x: leftEdge, y: barY, width: clickBound - leftEdge, height: barHeight)
            result.append(Stretch(kind: .collapse(clickRect: rect), rect: rect))
            if rightEdge > clickBound {
                let tail = ScreenRect(x: clickBound, y: barY, width: rightEdge - clickBound, height: barHeight)
                result.append(Stretch(kind: .collapse(clickRect: nil), rect: tail))
            }
        } else {
            let rect = ScreenRect(x: leftEdge, y: barY, width: rightEdge - leftEdge, height: barHeight)
            result.append(Stretch(kind: .collapse(clickRect: nil), rect: rect))
        }
        return result
    }

    public static func target(atX x: Double, y: Double, in targets: [Stretch], display: DisplayMetrics) -> Stretch? {
        let barBottom = display.frame.maxY - max(MenuBarGeometry.barHeight(of: display), MenuBarGeometry.leastBarHeight)
        guard y >= barBottom, y <= display.frame.maxY else { return nil }
        return targets.first { stretch in x >= stretch.rect.minX && x < stretch.rect.maxX }
    }

    private static func scrollDirection(deltaX: Double, deltaY: Double) -> Action? {
        if abs(deltaX) > abs(deltaY) {
            if deltaX <= -2.0 { return .show }
            if deltaX >= 2.0 { return .hide }
            return nil
        }
        if deltaY > 0 { return .show }
        if deltaY < 0 { return .hide }
        return nil
    }

    public static func action(
        for gesture: Gesture, hitting target: Stretch, visibility: ZoneVisibility, settings: MenuBarSettings
    ) -> Action? {
        switch (gesture, target.kind) {
        case (.hover, .reveal(let zone)):
            settings.revealOnHover && !visibility.isShown(zone) ? .show : nil
        case (.click, .reveal(let zone)):
            settings.revealOnClick && !visibility.isShown(zone) ? .show : nil
        case (.scroll(let deltaX, let deltaY), .reveal(let zone)):
            settings.revealOnScroll && scrollDirection(deltaX: deltaX, deltaY: deltaY) == .show
                && !visibility.isShown(zone) ? .show : nil
        case (.scroll(let deltaX, let deltaY), .collapse):
            settings.revealOnScroll && scrollDirection(deltaX: deltaX, deltaY: deltaY) == .hide
                && visibility.isShown(.hidden) ? .hide : nil
        case (.click, .collapse(let clickRect)):
            settings.revealOnClick && clickRect != nil && visibility.isShown(.hidden) ? .hide : nil
        default:
            nil
        }
    }

    /// What a hover that lasted the delay, a left click, or a scroll asks for in `zone`'s stretch: Hidden's stretch shows
    /// Hidden, and a scroll down in any stretch while Hidden shows hides it.
    public static func action(
        for gesture: Gesture, in zone: Zone, visibility: ZoneVisibility, settings: MenuBarSettings
    ) -> Action? {
        switch gesture {
        case .hover:
            return settings.revealOnHover && zone == .hidden && !visibility.isShown(.hidden) ? .show : nil
        case .click:
            return settings.revealOnClick && zone == .hidden && !visibility.isShown(.hidden) ? .show : nil
        case .scroll(let deltaX, let deltaY):
            guard settings.revealOnScroll, let direction = scrollDirection(deltaX: deltaX, deltaY: deltaY) else {
                return nil
            }
            if direction == .show {
                return zone == .hidden && !visibility.isShown(.hidden) ? .show : nil
            }
            return visibility.isShown(.hidden) ? .hide : nil
        }
    }

    public enum Gesture: Equatable, Sendable {
        case hover
        case click
        /// `scrollingDeltaX` and `scrollingDeltaY` as macOS gives them, after the user's choice of natural scrolling.
        case scroll(deltaX: Double = 0, deltaY: Double)
    }
}

/// Lets one scroll count, then none for `PointerReveal.scrollPause` (R10.b).
public struct ScrollGate: Sendable {
    private var lastCounted: ContinuousClock.Instant?

    public init() {}

    /// Whether a scroll at `time` counts; one that counts holds off the next ones.
    public mutating func admits(at time: ContinuousClock.Instant) -> Bool {
        if let lastCounted, lastCounted.duration(to: time) < PointerReveal.scrollPause {
            return false
        }
        lastCounted = time
        return true
    }
}

/// The time from a hotkey event to its action taking effect (SEARCH-08, R7), in milliseconds.
public struct LatencySummary: Equatable, Sendable {
    public var count: Int
    public var median: Double
    public var p95: Double
    public var maximum: Double

    /// The 40 ms that SEARCH-08 allows at the 95th percentile.
    public static let budget = 40.0

    /// The summary of `samples`, or nil without any (R7.d: no data is not a pass). The percentiles are nearest-rank.
    public init?(_ samples: [Double]) {
        let sorted = samples.filter(\.isFinite).sorted()
        guard !sorted.isEmpty else { return nil }
        func rank(_ share: Double) -> Double {
            sorted[max(0, Int((share * Double(sorted.count)).rounded(.up)) - 1)]
        }
        count = sorted.count
        median = rank(0.5)
        p95 = rank(0.95)
        maximum = sorted[sorted.count - 1]
    }

    /// Whether the 95th percentile is within the budget.
    public var withinBudget: Bool {
        p95 <= Self.budget
    }

    /// The log's line for the action named `name` (`ShortcutAction.logName`): counts and durations only (SEARCH-11).
    public func line(for name: String, label: String = "Shortcut latency") -> String {
        "\(label): \(name) \(count) presses, median \(Self.format(median)) ms, p95 \(Self.format(p95)) ms, "
            + "max \(Self.format(maximum)) ms"
    }

    private static func format(_ milliseconds: Double) -> String {
        String(format: "%.1f", milliseconds)
    }
}
