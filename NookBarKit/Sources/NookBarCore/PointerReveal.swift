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
    public static func stretches(
        frames: [ControlItem: ControlFrame], visibility: ZoneVisibility, display: DisplayMetrics
    ) -> [Zone: ScreenRect] {
        var found: [Zone: ScreenRect] = [:]
        for zone in [Zone.hidden, .alwaysHidden] where !visibility.isShown(zone) {
            let inView = [ControlItem.divider(of: zone), ControlItem.extensionItem(of: zone)]
                .compactMap { $0.flatMap { frames[$0] } }
                .filter { frame in
                    frame.drawn && frame.visible && frame.frame.width > 0 && frame.frame.minX >= display.frame.minX
                        && frame.frame.maxX <= display.frame.maxX
                }
                .map(\.frame)
            guard let first = inView.first else { continue }
            let minX = inView.map(\.minX).min() ?? first.minX
            let maxX = inView.map(\.maxX).max() ?? first.maxX
            found[zone] = ScreenRect(x: minX, y: first.y, width: maxX - minX, height: first.height)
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

    /// What a hover that lasted the delay, a left click, or a scroll asks for in `zone`'s stretch: Hidden's stretch shows
    /// Hidden, and a scroll down in any stretch while Hidden shows hides it.
    public static func action(
        for gesture: Gesture, in zone: Zone, visibility: ZoneVisibility, settings: MenuBarSettings
    ) -> Action? {
        switch gesture {
        case .hover:
            settings.revealOnHover && zone == .hidden && !visibility.isShown(.hidden) ? .show : nil
        case .click:
            settings.revealOnClick && zone == .hidden && !visibility.isShown(.hidden) ? .show : nil
        case .scroll(let deltaY):
            if !settings.revealOnScroll || deltaY == 0 {
                nil
            } else if deltaY > 0 {
                zone == .hidden && !visibility.isShown(.hidden) ? .show : nil
            } else {
                visibility.isShown(.hidden) ? .hide : nil
            }
        }
    }

    public enum Gesture: Equatable, Sendable {
        case hover
        case click
        /// `scrollingDeltaY` as macOS gives it, after the user's choice of natural scrolling.
        case scroll(deltaY: Double)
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
