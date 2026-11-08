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

/// The lengths of NookBar's dividers and extensions for the zones that show (HIDE-10, HIDE-31): a shown zone's divider is
/// `DividerLength.lined` with its line when lines are on, solid for Hidden and dashed for Always hidden when that zone
/// has items, else `DividerLength.shown`, and its extension stays on at 0 pt, a 16 pt gap (owner, 2026-11-08); a
/// collapsed zone's divider and extension are both `collapsedLength` long.
public enum ZoneLayout {
    public static func states(
        visibility: ZoneVisibility, collapsedLength: Double, lines: Bool, alwaysHiddenHasItems: Bool
    ) -> [ControlItem: ControlState] {
        var states: [ControlItem: ControlState] = [:]
        for zone in [Zone.alwaysHidden, .hidden] {
            guard let divider = ControlItem.divider(of: zone), let extensionItem = ControlItem.extensionItem(of: zone)
            else { continue }
            if visibility.isShown(zone) {
                let line: ControlState.Line? =
                    switch (lines, zone) {
                    case (false, _): nil
                    case (true, .hidden): .solid
                    case (true, _): alwaysHiddenHasItems ? .dashed : nil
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
