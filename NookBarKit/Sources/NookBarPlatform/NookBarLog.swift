import Foundation
import os

/// NookBar's loggers, under the subsystem that `make logs` follows. Logs show only counts, durations, enum cases,
/// versions and error domains with codes in public; text from other apps, rules, networks, devices, commands, URLs or
/// paths is logged private or not at all (DIAG-03). Numbers need no privacy argument: the log shows them by default.
public enum NookBarLog {
    public static let subsystem = "com.lucasvu-labs.nookbar"
    public static let app = Logger(subsystem: subsystem, category: "app")
    public static let scanner = Logger(subsystem: subsystem, category: "scanner")
    /// The zones: NookBar's items placed, zones shown and collapsed, lengths lowered, problems (slice 4).
    public static let zones = Logger(subsystem: subsystem, category: "zones")
    /// The saved layout and NookBar's arranging: saves, runs and their results, drags posted (slice 5).
    public static let layout = Logger(subsystem: subsystem, category: "layout")
    /// The secondary bar: opened and closed, delegated clicks and their results, NookBar's own items (slice 6).
    public static let bar = Logger(subsystem: subsystem, category: "bar")
    /// The global shortcuts, their presses and latency, Quick Search and the pointer's reveals (slice 7).
    public static let shortcuts = Logger(subsystem: subsystem, category: "shortcuts")
    /// The rules: what fired, what was skipped and why, sources, leases and checks, never a name or a command (slice 9).
    public static let rules = Logger(subsystem: subsystem, category: "rules")
    /// The menu bar's style: its overlays made, hidden, shown and closed, their order, never a colour, a display's name
    /// or UUID, or a wallpaper's path (slice 11).
    public static let style = Logger(subsystem: subsystem, category: "style")
    /// Intervals `make measure` reads back with `log show --signpost`, such as the launch.
    public static let signposter = OSSignposter(subsystem: subsystem, category: .pointsOfInterest)

    /// An error as a log may show it in public: its domain and code, never its message, which can hold a path or a
    /// name.
    public static func describe(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }
}
