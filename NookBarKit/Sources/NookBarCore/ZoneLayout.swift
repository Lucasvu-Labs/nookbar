/// What one of NookBar's dividers or extensions should be: its length and the line it draws. Every item stays on: NookBar
/// never changes an item's `isVisible` (owner, 2026-11-08).
public struct ControlState: Equatable, Sendable {
    /// The faint line a shown zone's divider draws (HIDE-10).
    public enum Line: String, Sendable {
        case solid
        case dashed
    }

    public var length: Double
    public var line: Line?

    public init(length: Double, line: Line? = nil) {
        self.length = length
        self.line = line
    }
}

/// The lengths of NookBar's dividers and extensions for the zones that show (HIDE-10, HIDE-31, ADR-FURL-2026-11-17-007): a shown zone's divider is
/// `DividerLength.lined` with its line when lines are on, solid for Hidden and dashed for Always hidden when that zone
/// has items, else `DividerLength.shown`, and its extension stays on at 0 pt, a 16 pt gap; a collapsed zone's divider
/// and extension are both `collapsedLength` long unless Always hidden is confirmed empty (`alwaysHiddenEmpty`).
public enum ZoneLayout {
    public static func states(
        visibility: ZoneVisibility, collapsedLength: Double, lines: Bool, alwaysHiddenHasItems: Bool,
        alwaysHiddenEmpty: Bool = false
    ) -> [ControlItem: ControlState] {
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
                states[divider] = ControlState(
                    length: line == nil ? DividerLength.shown : DividerLength.lined, line: line)
                states[extensionItem] = ControlState(length: 0)
            } else {
                states[divider] = ControlState(length: collapsedLength)
                states[extensionItem] = ControlState(length: collapsedLength)
            }
        }
        return states
    }
}
