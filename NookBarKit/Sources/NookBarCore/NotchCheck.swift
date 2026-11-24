/// Which Visible items, right of NookBar's icon, leave the icon no room right of a display's notch (HIDE-08, R2 of
/// SPEC-FURL-2026-11-10-001, R4 of SPEC-FURL-2026-11-20-003). macOS lays status items out from the right edge of every
/// display's menu bar (Q1) and, on macOS 27, puts those that do not fit right of the notch left of it, so the room the
/// icon and the items right of it take on the reading's menu bar is set against the room right of each notch.
public enum NotchCheck {
    /// What NookBar leaves free beside a notch: MenuBarAgent's » of 18 pt with its gap, and the margin macOS keeps
    /// beside the notch, as the built-in display showed them on 2026-11-20 (R4 of SPEC-FURL-2026-11-20-003), where
    /// Switchboard's wings also sit, 48 pt at most on each side. Three rules use it: the room right of the notch for
    /// Visible (HIDE-08), the room for the zones a click shows or the hold keeps (HIDE-05, HIDE-06), and the band on
    /// each side of the notch where NookBar never clicks for the user (BAR-03); ADR-FURL-2026-11-24-002.
    public static let clearance = 48.0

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

    /// The Visible items of `reading` that must go for NookBar's icon and the rest of Visible to fit right of the notch of
    /// one of `displays`, the main display first, with `clearance` to spare. The icon and every item right of it on the
    /// reading's menu bar take their widths, the gaps between them as the reading shows them (a gap across that bar's
    /// own notch counts as its usual gap) and the room left at the right edge. Items with a stable key that are not
    /// locked go from the one next to the icon, each with the gap after it, until the rest fits.
    public static func check(_ reading: MenuBarReading, displays: [DisplayMetrics]) -> Result {
        guard let icon = reading.identities.firstIndex(of: .own(ControlItem.icon.identifier)) else {
            return Result(iconFound: false, visible: 0, keys: [])
        }
        let iconFrame = reading.items[icon].reading.frame
        let holder = MenuBarGeometry.display(holding: iconFrame, in: displays)
        var visible = 0
        var row: [(frame: ScreenRect, key: ItemKey?)] = [(iconFrame, nil)]
        for index in reading.identities.indices where index > icon {
            let identity = reading.identities[index]
            let movable = identity.stableKey.flatMap { LockedItems.isLocked(identity) ? nil : $0 }
            if movable != nil {
                visible += 1
            }
            let frame = reading.items[index].reading.frame
            // An item off the reading's menu bar takes no room on it.
            guard let holder, MenuBarGeometry.display(holding: frame, in: displays) == holder else { continue }
            row.append((frame, movable))
        }
        let rooms = displays.compactMap { display in
            MenuBarGeometry.menuBar(on: display).notch.map { display.frame.maxX - $0.upperBound - clearance }
        }
        guard let holder, let room = rooms.min(), let last = row.last else {
            return Result(iconFound: true, visible: visible, keys: [])
        }
        let gaps = gaps(between: row.map(\.frame), across: MenuBarGeometry.menuBar(on: holder).notch)
        var taken =
            row.reduce(0) { $0 + $1.frame.width } + gaps.reduce(0, +) + max(0, holder.frame.maxX - last.frame.maxX)
        var keys: [ItemKey] = []
        for index in row.indices.dropFirst() where taken > room {
            guard let key = row[index].key else { continue }
            keys.append(key)
            taken -= row[index].frame.width + (index < gaps.count ? gaps[index] : gaps[index - 1])
        }
        return Result(iconFound: true, visible: visible, keys: keys)
    }

    /// The gaps between neighbouring `frames`, left to right. One that spans `notch`, from left of it to right of it,
    /// counts as the median of the others, since macOS jumps the notch there (R4 of SPEC-FURL-2026-11-20-003).
    static func gaps(between frames: [ScreenRect], across notch: ClosedRange<Double>?) -> [Double] {
        let neighbours = Array(zip(frames, frames.dropFirst()))
        let spansNotch = neighbours.map { left, right in
            notch.map {
                left.maxX <= $0.lowerBound + ControlCheck.tolerance
                    && right.minX >= $0.upperBound - ControlCheck.tolerance
            } ?? false
        }
        let measured = neighbours.map { left, right in max(0, right.minX - left.maxX) }
        let usual = measured.indices.filter { !spansNotch[$0] }.map { measured[$0] }.sorted()
        let median = usual.isEmpty ? 0 : usual[(usual.count - 1) / 2]
        return measured.indices.map { spansNotch[$0] ? median : measured[$0] }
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
