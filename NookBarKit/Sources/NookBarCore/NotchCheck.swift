/// Which items a reading shows under a display's notch (HIDE-08, R2): the Visible items, right of NookBar's icon, with a
/// stable key and not locked, whose frames overlap a notch, measured on the notch's display or projected onto it from
/// the display whose menu bar the reading shows, at the same distance from the right edge, since macOS lays status
/// items out from the right edge of every display's menu bar (Q1).
public enum NotchCheck {
    /// What one check found.
    public struct Result: Equatable, Sendable {
        /// Whether the reading holds NookBar's icon, without which NookBar cannot tell Visible items (Q13).
        public var iconFound: Bool
        /// How many Visible items with a stable key that are not locked the check looked at.
        public var visible: Int
        /// The keys of those under a notch, left to right.
        public var keys: [ItemKey]

        public init(iconFound: Bool, visible: Int, keys: [ItemKey]) {
            self.iconFound = iconFound
            self.visible = visible
            self.keys = keys
        }
    }

    /// The Visible items of `reading` under a notch of one of `displays`, the main display first. Overlapping means
    /// covering some of the notch's inside: an item that only touches its edge is not under it.
    public static func check(_ reading: MenuBarReading, displays: [DisplayMetrics]) -> Result {
        guard let icon = reading.identities.firstIndex(of: .own(ControlItem.icon.identifier)) else {
            return Result(iconFound: false, visible: 0, keys: [])
        }
        let notched = displays.compactMap { display in
            MenuBarGeometry.menuBar(on: display).notch.map { (display: display, notch: $0) }
        }
        var visible = 0
        var keys: [ItemKey] = []
        for index in reading.identities.indices where index > icon {
            let identity = reading.identities[index]
            guard let key = identity.stableKey, !LockedItems.isLocked(identity) else { continue }
            visible += 1
            let frame = reading.items[index].reading.frame
            guard let holder = MenuBarGeometry.display(holding: frame, in: displays) else { continue }
            let under = notched.contains { target in
                let span = span(of: frame, from: holder, on: target.display)
                return span.lowerBound < target.notch.upperBound && span.upperBound > target.notch.lowerBound
            }
            if under {
                keys.append(key)
            }
        }
        return Result(iconFound: true, visible: visible, keys: keys)
    }

    /// The x span `frame`, on `holder`'s menu bar, takes on `target`'s: the same on the same display, else as far from
    /// `target`'s right edge as it is from `holder`'s.
    public static func span(of frame: ScreenRect, from holder: DisplayMetrics, on target: DisplayMetrics)
        -> ClosedRange<Double>
    {
        let shift = target.frame.maxX - holder.frame.maxX
        return (frame.minX + shift)...(frame.maxX + shift)
    }
}
