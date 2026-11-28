import Foundation

/// Why NookBar rebuilt the style's overlays (R9 of slice 11).
public enum StyleCause: String, Sendable {
    case launch
    case displays
    case wake
    case space
    /// The second look, 1 s after a change of Space.
    case spaceSettled = "space-settled"
    case appActivated = "app-activated"
    case edit
    case reset
    /// A reading of the bar's items, for the pills (R4 of slice 14).
    case items
    /// A zone showed or hid, and the pills follow it with a short transition (ADR-FURL-2026-11-26-007, R12 of
    /// SPEC-FURL-2026-11-28-001).
    case zones
}

/// What the style's overlays did, for the log in category `style`: counts, kinds and a display's place among the
/// displays, never its name or UUID, a colour or a wallpaper's path (INV5 of slice 11).
public enum StyleEvent: Equatable, Sendable {
    /// At launch: whether the style is on, the overlays made, and the windows of processes named NookBar found at the
    /// menu level before its own were made, as a copy killed with `kill -9` would leave (R7.a, R7.d).
    case started(on: Bool, overlays: Int, nookBarWindows: Int)
    /// The overlays now up, of the displays there are, and why (R9).
    case overlays(Int, of: Int, cause: StyleCause)
    /// How many of the overlays on screen sit behind their display's menu bar (R2.a).
    case order(behind: Int, of: Int)
    /// An overlay stood in front of its display's menu bar, `display` of `displays`, and was hidden (R2.b).
    case covered(display: Int, of: Int)
    /// The window list never showed the overlay of `display` of `displays`, so it was hidden (R2).
    case notListed(display: Int, of: Int)
    /// The menu bar of `display` of `displays` is not shown, so its overlay is hidden, or shown again (R9.c).
    case barHidden(display: Int, of: Int)
    case barShown(display: Int, of: Int)
    /// The window list could not be read: every overlay is hidden (R9.d).
    case windowListUnreadable
    /// With Pills on, the pills drawn and the displays they are on (R4 of slice 14).
    case pills(Int, displays: Int)
    /// Measure the Menu Bar pictured the bar of `display` of `displays`, or got nothing (R5 of slice 14).
    case measured(display: Int, of: Int, known: Bool)
    /// Quitting closed the overlays; the looks applied after the launch's rebuild and the transitions run (R6.a, R7.c).
    case closed(Int, appliedAfterLaunch: Int, transitions: Int)
    /// A trusted reading held none of NookBar's items while they are drawn, so the pills read the bar again, the
    /// `attempt`th time of at most `of` (ADR-FURL-2026-11-26-005, R2 of SPEC-FURL-2026-11-28-001, SCAN-08).
    case pillsReadAgain(Int, of: Int)

    public var logLine: String {
        switch self {
        case .started(let on, let overlays, let windows):
            "Style: \(on ? "on" : "off"), \(overlays) overlays, \(windows) NookBar windows at the menu level"
        case .overlays(let count, let displays, let cause):
            "Style overlays: \(count) of \(displays) displays (\(cause.rawValue))"
        case .order(let behind, let of):
            "Style overlay order: behind the menu bar on \(behind) of \(of) displays"
        case .covered(let display, let of):
            "Style overlay covered the menu bar on display \(display) of \(of); hidden"
        case .notListed(let display, let of):
            "Style overlay not in the window list on display \(display) of \(of); hidden"
        case .barHidden(let display, let of):
            "Style overlay hidden: no menu bar on display \(display) of \(of)"
        case .barShown(let display, let of):
            "Style overlay shown again: the menu bar is back on display \(display) of \(of)"
        case .windowListUnreadable:
            "Style overlays hidden: the window list could not be read"
        case .pills(let count, let displays):
            "Style pills: \(count) on \(displays) displays"
        case .measured(let display, let of, true):
            "Style contrast: measured the menu bar on display \(display) of \(of)"
        case .measured(let display, let of, false):
            "Style contrast: no picture of the menu bar on display \(display) of \(of)"
        case .closed(let count, let applied, let transitions):
            "Style overlays closed: \(count); looks applied after launch: \(applied), transitions: \(transitions)"
        case .pillsReadAgain(let attempt, let of):
            "Scan style-read-again: no item of NookBar's in a trusted reading, read again (\(attempt) of \(of))"
        }
    }
}

/// Copy Diagnostics' style line (R7.f of slice 11): kinds and counts only.
public struct StyleDiagnostics: Equatable, Sendable {
    public var on: Bool
    public var fill: StyleFill.Kind
    public var perDisplay: Bool
    public var overlays: Int
    public var displays: Int
    public var hidden: Int

    public init(on: Bool, fill: StyleFill.Kind, perDisplay: Bool, overlays: Int, displays: Int, hidden: Int) {
        self.on = on
        self.fill = fill
        self.perDisplay = perDisplay
        self.overlays = overlays
        self.displays = displays
        self.hidden = hidden
    }

    public var line: String {
        guard on else { return "Style: off" }
        return "Style: on, fill \(fill.rawValue), per-display \(perDisplay ? "on" : "off"), "
            + "overlays \(overlays) of \(displays) displays, hidden \(hidden)"
    }
}
