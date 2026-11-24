import Foundation

/// How long the Hidden zone's filler is while that zone is collapsed (HIDE-31, SPEC-FURL-2026-11-24-004). MenuBarAgent
/// draws its « when the first item that does not fit, the collapsed pair's divider, would fit beside the front app's
/// name once the menus fold (finding 43), and the pair cannot grow: its divider is at the widest display's ceiling and
/// its extension at the length the narrowest bar keeps. Length between the two moves the place the divider would start
/// at to the left, where it fits beside no name (finding 44, G13). The rule applies only while displays of different
/// widths are connected and NookBar's windows are on the widest: the cases G13 measured.
public enum HiddenFiller {
    /// The room MenuBarAgent's « takes left of the last item that fits: its 18 pt with 7 pt on each side (finding 43).
    public static let chevronSlot = 32.0
    /// The longest the filler gets (R2): enough for an icon up to about x 2380 on a 2560 pt display.
    public static let maximum = 400.0
    /// How far from its display's left edge the divider may be due before the filler changes (R3). The shortest app
    /// names end near x 75, so a divider due at 40 or less still fits beside none.
    public static let band = 40.0

    /// Where the divider's window would start, were it to fit, in points from the left edge of the display that holds
    /// `icon`, the icon's window: left of the windows of the filler and the extension, the « and its own window, each
    /// window 16 pt longer than its item (R2). Nil where the rule does not apply: no display holds the icon, the
    /// displays are of one width, or the icon is on a display narrower than the widest.
    public static func dividerStart(
        icon: ScreenRect, displays: [DisplayMetrics], pair: CollapsedPair, filler: Double
    ) -> Double? {
        guard let display = widest(holding: icon, in: displays) else { return nil }
        return dividerStart(
            iconX: icon.minX - display.frame.minX, dividerLength: pair.dividerLength,
            extensionLength: pair.extensionLength, filler: filler)
    }

    /// The same place for an icon whose window starts `iconX` points from its display's left edge, whatever the
    /// displays: the sum alone, which probe G13 measures against (D7).
    public static func dividerStart(
        iconX: Double, dividerLength: Double, extensionLength: Double, filler: Double
    ) -> Double {
        let padding = ControlCheck.windowPadding
        return iconX - (filler + padding) - (extensionLength + padding) - chevronSlot - (dividerLength + padding)
    }

    /// The filler's length for a zone that collapses now: what puts the divider's start at 0, in whole points, between
    /// 0 and `maximum`; 0 where the rule does not apply (R2).
    public static func length(icon: ScreenRect, displays: [DisplayMetrics], pair: CollapsedPair) -> Double {
        guard let start = dividerStart(icon: icon, displays: displays, pair: pair, filler: 0) else { return 0 }
        return min(max(start.rounded(), 0), maximum)
    }

    /// The filler's length while its zone stays collapsed and the icon has moved: `current` while the divider's start,
    /// with that length, stays within `band` of 0, else the length for where the icon is now (R3).
    public static func next(
        current: Double, icon: ScreenRect, displays: [DisplayMetrics], pair: CollapsedPair
    ) -> Double {
        guard let start = dividerStart(icon: icon, displays: displays, pair: pair, filler: current) else { return 0 }
        return abs(start) <= band ? current : length(icon: icon, displays: displays, pair: pair)
    }

    /// The log's line for a filler just set: its length and the icon's x from its display's left edge
    /// (`iconX(_:displays:)`), in whole points (R2.f). Numbers only.
    public static func logLine(length: Double, iconX: Double) -> String {
        "Filler: \(Int(length.rounded())) pt for an icon at x \(Int(iconX.rounded()))"
    }

    /// The icon's x from the left edge of the display that holds it; its own x where no display does.
    public static func iconX(_ icon: ScreenRect, displays: [DisplayMetrics]) -> Double {
        icon.minX - (displays.first { holds($0, icon) }?.frame.minX ?? 0)
    }

    /// The display that holds `icon`, when it is the widest of displays that differ in width.
    private static func widest(holding icon: ScreenRect, in displays: [DisplayMetrics]) -> DisplayMetrics? {
        let widths = displays.map { $0.frame.width.rounded() }
        guard let display = displays.first(where: { holds($0, icon) }), let most = widths.max(),
            let least = widths.min(), least < most, display.frame.width.rounded() == most
        else { return nil }
        return display
    }

    private static func holds(_ display: DisplayMetrics, _ icon: ScreenRect) -> Bool {
        icon.midX >= display.frame.minX && icon.midX < display.frame.maxX && icon.midY >= display.frame.minY
            && icon.midY <= display.frame.maxY
    }
}
