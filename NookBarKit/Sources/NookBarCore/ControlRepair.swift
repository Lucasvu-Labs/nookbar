import Foundation

/// Plans the minimum tagged `⌘`-drags needed to return NookBar's control items to canonical touching order left of
/// NookBar's icon (`alwaysHiddenDivider`, `alwaysHiddenExtension`, ..., `hiddenDivider`, `hiddenFiller`,
/// `hiddenExtension`, `icon`). The filler is moved when the reading lists it and never asked for
/// (SPEC-FURL-2026-11-24-004): without it the hidden divider goes against the hidden extension, as before.
public enum ControlRepair {
    public struct PlannedMove: Equatable, Sendable {
        public var control: ControlItem
        public var anchor: ControlItem
        public var beforeAnchor: Bool
        public var points: DragPoints

        public init(control: ControlItem, anchor: ControlItem, beforeAnchor: Bool, points: DragPoints) {
            self.control = control
            self.anchor = anchor
            self.beforeAnchor = beforeAnchor
            self.points = points
        }
    }

    public static func nextMove(
        in reading: MenuBarReading,
        ownSpans: [ControlItem: ClosedRange<Double>] = [:],
        anchorHiddenPairToIcon: Bool = true
    ) -> PlannedMove? {
        var indices: [ControlItem: Int] = [:]
        for control in ControlItem.required {
            guard let idx = reading.identities.firstIndex(of: .own(control.identifier)) else {
                return nil
            }
            indices[control] = idx
        }
        let filler = reading.identities.firstIndex(of: .own(ControlItem.hiddenFiller.identifier))
        indices[.hiddenFiller] = filler
        guard let ahDiv = indices[.alwaysHiddenDivider],
            let ahExt = indices[.alwaysHiddenExtension],
            let hDiv = indices[.hiddenDivider],
            let hExt = indices[.hiddenExtension],
            let icon = indices[.icon]
        else { return nil }

        func span(of control: ControlItem, at index: Int) -> ClosedRange<Double>? {
            if let explicit = ownSpans[control], explicit.upperBound > explicit.lowerBound {
                return explicit
            }
            let frame = reading.items[index].reading.frame
            guard frame.width > 0 else { return nil }
            return frame.minX...frame.maxX
        }

        func drag(_ control: ControlItem, against anchor: ControlItem, beforeAnchor: Bool) -> PlannedMove? {
            guard let fromIndex = indices[control], let anchorIndex = indices[anchor],
                let fromSpan = span(of: control, at: fromIndex),
                let anchorSpan = span(of: anchor, at: anchorIndex)
            else { return nil }
            let start = ScreenPoint(
                x: (fromSpan.lowerBound + fromSpan.upperBound) / 2,
                y: reading.items[fromIndex].reading.frame.midY)
            let share = beforeAnchor ? ItemDrag.nearShare : ItemDrag.farShare
            let endX = anchorSpan.lowerBound + share * (anchorSpan.upperBound - anchorSpan.lowerBound)
            return PlannedMove(
                control: control,
                anchor: anchor,
                beforeAnchor: beforeAnchor,
                points: DragPoints(start: start, end: ScreenPoint(x: endX, y: start.y)))
        }

        if anchorHiddenPairToIcon, hExt != icon - 1 {
            return drag(.hiddenExtension, against: .icon, beforeAnchor: true)
        }
        if let filler {
            if filler != hExt - 1 {
                return drag(.hiddenFiller, against: .hiddenExtension, beforeAnchor: true)
            }
            if hDiv != filler - 1 {
                return drag(.hiddenDivider, against: .hiddenFiller, beforeAnchor: true)
            }
        } else if hDiv != hExt - 1 {
            return drag(.hiddenDivider, against: .hiddenExtension, beforeAnchor: true)
        }
        if ahExt >= hDiv {
            return drag(.alwaysHiddenExtension, against: .hiddenDivider, beforeAnchor: true)
        }
        if ahDiv > ahExt {
            return drag(.alwaysHiddenDivider, against: .alwaysHiddenExtension, beforeAnchor: true)
        }
        if ahDiv + 1 < ahExt {
            return drag(.alwaysHiddenExtension, against: .alwaysHiddenDivider, beforeAnchor: false)
        }
        return nil
    }

    /// Whether `reading` lists the Hidden zone's filler anywhere but right before that zone's extension, so that a
    /// repair would move it (R5 of SPEC-FURL-2026-11-24-004); false while the reading lacks either.
    public static func fillerMisplaced(in reading: MenuBarReading) -> Bool {
        guard let filler = reading.identities.firstIndex(of: .own(ControlItem.hiddenFiller.identifier)),
            let hiddenExtension = reading.identities.firstIndex(of: .own(ControlItem.hiddenExtension.identifier))
        else { return false }
        return filler != hiddenExtension - 1
    }

    /// The items `reading` lists between NookBar's hidden extension and its icon, left to right: an item there stays in
    /// view when Hidden collapses (ADR-FURL-2026-11-26-005). Empty when the two touch; nil when the reading lacks
    /// either or lists the icon first, so that the caller cannot mistake a reading it cannot judge for an empty gap.
    public static func itemsBetweenHiddenExtensionAndIcon(in reading: MenuBarReading) -> [ItemIdentity]? {
        guard let hiddenExtension = reading.identities.firstIndex(of: .own(ControlItem.hiddenExtension.identifier)),
            let icon = reading.identities.firstIndex(of: .own(ControlItem.icon.identifier)),
            hiddenExtension < icon
        else { return nil }
        return Array(reading.identities[(hiddenExtension + 1)..<icon])
    }

    public static func landed(_ move: PlannedMove, in reading: MenuBarReading) -> Bool {
        guard let fromIndex = reading.identities.firstIndex(of: .own(move.control.identifier)),
            let anchorIndex = reading.identities.firstIndex(of: .own(move.anchor.identifier))
        else { return false }
        return move.beforeAnchor ? fromIndex + 1 == anchorIndex : anchorIndex + 1 == fromIndex
    }
}
