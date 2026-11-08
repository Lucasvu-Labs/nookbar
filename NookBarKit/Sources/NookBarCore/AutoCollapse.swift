/// When a zone the user opened closes on its own (HIDE-04).
public enum AutoCollapse {
    /// The delay, in seconds, from the user opening a zone to the first time NookBar asks.
    public static let defaultDelay = 5
    public static let delays = 1...60
    /// How long NookBar waits before it asks again.
    public static let retry: Duration = .seconds(2)

    public enum Decision: Equatable, Sendable {
        case collapse
        case wait(Duration)
    }

    /// `seconds` kept within `delays`.
    public static func clamped(_ seconds: Int) -> Int {
        min(max(seconds, delays.lowerBound), delays.upperBound)
    }

    /// Collapse when the pointer is off the menu bar, no menu is open and no rule holds the zone; otherwise ask again
    /// after `retry`.
    public static func decide(pointerInMenuBar: Bool, menuOpen: Bool, pinned: Bool) -> Decision {
        pointerInMenuBar || menuOpen || pinned ? .wait(retry) : .collapse
    }
}
