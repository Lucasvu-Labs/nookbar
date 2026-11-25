/// What one of NookBar's dividers or extensions should be: its length and the line it draws. Every item stays on: NookBar
/// never changes an item's `isVisible` (owner, 2026-11-08).
public struct ControlState: Equatable, Sendable {
    /// The mark a shown zone's divider draws (HIDE-10), or its extension's arrow (R2 of SPEC-FURL-2026-11-19-002).
    public enum Line: String, Sendable {
        case solid
        case dashed
        case arrow
    }

    public var length: Double
    public var line: Line?
    public var trimmed: Bool

    public init(length: Double, line: Line? = nil, trimmed: Bool = false) {
        self.length = length
        self.line = line
        self.trimmed = trimmed
    }
}

/// The lengths of NookBar's dividers and extensions for the zones that show (HIDE-10, HIDE-31, ADR-FURL-2026-11-25-002):
/// a shown zone's divider is `DividerLength.lined` with its line when lines are on, solid for Hidden and dashed for
/// Always hidden when that zone has items, else `DividerLength.shown`, and its extension stays on at 1 pt trimmed (or
/// 0 pt, a 16 pt gap, untrimmed), or with the Arrow gap `DividerLength.arrow` with its arrow (ADR-FURL-2026-11-25-001);
/// a collapsed zone's divider and extension take `collapsed`'s lengths, with no mark, unless Always hidden is confirmed
/// empty (`alwaysHiddenEmpty`), which keeps it compact with no arrow, since it has nothing to collapse. The Hidden
/// zone's filler takes `fillerLength` while Hidden is collapsed and 1 pt trimmed (0 pt untrimmed) while it shows
/// (`HiddenFiller`).
public enum ZoneLayout {
    /// The states with a collapsed zone's divider and extension at `collapsed`'s lengths.
    public static func states(
        visibility: ZoneVisibility, collapsed: CollapsedPair, lines: Bool, alwaysHiddenHasItems: Bool,
        alwaysHiddenEmpty: Bool = false, gap: DividerGap = .blank, fillerLength: Double = 0,
        trimMargins: Bool = false, untrimmedControls: Set<ControlItem> = []
    ) -> [ControlItem: ControlState] {
        func isTrimmed(_ control: ControlItem) -> Bool {
            trimMargins && !untrimmedControls.contains(control)
        }
        var states: [ControlItem: ControlState] = [:]
        for zone in [Zone.alwaysHidden, .hidden] {
            guard let divider = ControlItem.divider(of: zone), let extensionItem = ControlItem.extensionItem(of: zone)
            else { continue }
            let shown = visibility.isShown(zone)
            if shown || (zone == .alwaysHidden && alwaysHiddenEmpty) {
                let line: ControlState.Line? =
                    switch (lines, zone, shown) {
                    case (_, _, false), (false, _, _): nil
                    case (true, .hidden, true): .solid
                    case (true, .alwaysHidden, true): alwaysHiddenHasItems ? .dashed : nil
                    default: nil
                    }
                let dividerTrimmed = isTrimmed(divider)
                states[divider] = ControlState(
                    length: line == nil ? DividerLength.shown : DividerLength.lined, line: line, trimmed: dividerTrimmed
                )
                let arrow = gap == .arrow && shown && !(zone == .alwaysHidden && alwaysHiddenEmpty)
                let extensionTrimmed = isTrimmed(extensionItem)
                states[extensionItem] =
                    arrow
                    ? ControlState(length: DividerLength.arrow, line: .arrow, trimmed: extensionTrimmed)
                    : ControlState(length: extensionTrimmed ? DividerLength.shown : 0, trimmed: extensionTrimmed)
            } else {
                states[divider] = ControlState(length: collapsed.dividerLength)
                states[extensionItem] = ControlState(length: collapsed.extensionLength)
            }
        }
        // The filler has length only beside a collapsed Hidden pair (R3.c of SPEC-FURL-2026-11-24-004); while Hidden
        // shows with trimmed margins it takes 1 pt so its window keeps width > 0 and a distinct x (R2).
        let fillerTrimmed = isTrimmed(.hiddenFiller)
        states[.hiddenFiller] =
            visibility.isShown(.hidden)
            ? ControlState(length: fillerTrimmed ? DividerLength.shown : 0, trimmed: fillerTrimmed)
            : ControlState(length: fillerLength)
        return states
    }
}

/// How the gap beside a shown zone's divider looks (R1, R2 of SPEC-FURL-2026-11-19-002, ADR-FURL-2026-11-25-001): the
/// zone's extension stays empty at 0 pt, or draws an arrow that collapses the zone. Both styles keep every item on.
public enum DividerGap: String, CaseIterable, Sendable {
    case blank
    case arrow

    public static let `default` = DividerGap.blank
}

extension DividerGap: Codable {
    /// An unknown value, as a hand-edited file or a later build may hold, reads as Blank.
    public init(from decoder: any Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = DividerGap(rawValue: name) ?? .default
    }
}
