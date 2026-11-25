/// Where one ⌘-drag starts and ends, in the coordinates of events and Accessibility: from the main display's top left
/// corner, y growing downwards.
public struct DragPoints: Equatable, Sendable {
    public var start: ScreenPoint
    public var end: ScreenPoint

    public init(start: ScreenPoint, end: ScreenPoint) {
        self.start = start
        self.end = end
    }
}

/// The points of a planned move in a reading of the bar (HIDE-01, R1, R2, D4). macOS drops a ⌘-dragged item beside the
/// item under the pointer, on the side of that item's middle the pointer is on (S0, G2: "past its middle"). So a drop
/// lands right of an anchor three quarters across it, or left of the anchor's right neighbour a quarter across that
/// neighbour. NookBar's divider is 1 pt and its extension 0 pt while a zone shows, so after a pair, or before the
/// leftmost item, the drop goes a quarter across the next item; and NookBar's own items count with the frames AppKit
/// gives their windows, their length plus 16 pt (finding 18), so a drop never lands on a sliver or between a divider
/// and its extension (INV2).
public enum ItemDrag {
    /// How far across the anchor a drop goes to land right of it: past its middle, with room for the bar moving a few
    /// points (finding 12).
    public static let farShare = 0.75
    /// How far across the item right of the anchor a drop goes to land left of it.
    public static let nearShare = 0.25

    /// The drag for `move` in `reading`: from the item's centre to where it lands right after its anchor, at the item's
    /// height. `ownSpans` gives the horizontal extent of NookBar's own items as AppKit frames their windows; an item it
    /// lacks counts with its Accessibility frame. Nil when the item or the anchor is not in the reading, the item has no
    /// width, or it already sits right after its anchor.
    public static func points(
        for move: ItemMove, in reading: MenuBarReading, ownSpans: [ControlItem: ClosedRange<Double>] = [:],
        ownItemSpans: [ItemKey: ClosedRange<Double>] = [:]
    ) -> DragPoints? {
        let identities = reading.identities
        guard let from = identities.firstIndex(where: { $0.arrangementKey == move.item }) else { return nil }
        let item = reading.items[from].reading.frame
        func span(_ index: Int) -> ClosedRange<Double> {
            if let control = ControlItem(identities[index]), let span = ownSpans[control] {
                return span
            }
            if let key = identities[index].arrangementKey, let span = ownItemSpans[key] {
                return span
            }
            let frame = reading.items[index].reading.frame
            return frame.minX...frame.maxX
        }
        let fromSpan = span(from)
        guard fromSpan.upperBound > fromSpan.lowerBound, !landed(move, in: reading) else { return nil }
        let start = ScreenPoint(x: (fromSpan.lowerBound + fromSpan.upperBound) / 2, y: item.midY)
        func across(_ index: Int, _ share: Double) -> DragPoints {
            let extent = span(index)
            return DragPoints(
                start: start,
                end: ScreenPoint(x: extent.lowerBound + share * (extent.upperBound - extent.lowerBound), y: start.y))
        }
        switch move.after {
        case .item, .control(.icon):
            guard let anchor = anchorIndex(move.after, in: identities) else { return nil }
            // ADR-FURL-2026-11-25-002: rightward moves clear past anchor's right edge into 0.25 of the next non-zone item (>= 8 pt).
            if from < anchor, anchor + 1 < identities.count,
                ControlItem(identities[anchor + 1])?.zone == nil
            {
                let nextExtent = span(anchor + 1)
                if nextExtent.upperBound - nextExtent.lowerBound >= 8 {
                    return across(anchor + 1, nearShare)
                }
            }
            return across(anchor, farShare)
        case nil:
            // The item is not first, or it would have landed: the leftmost item is another.
            return across(0, nearShare)
        case .control:
            // The item does not sit right after the pair, or it would have landed: the item there is another.
            guard let anchor = anchorIndex(move.after, in: identities), anchor + 1 < identities.count else {
                return nil
            }
            return across(anchor + 1, nearShare)
        }
    }

    /// Whether `move`'s item sits in its target planner slot after `anchor` in `reading` (or before all planner items
    /// when `move.after` is nil), allowing intervening non-planner items (`.system`, `LockedItems`, non-control `.own`)
    /// only while every present divider+extension pair still touches (`INV2`).
    public static func landed(_ move: ItemMove, in reading: MenuBarReading) -> Bool {
        let identities = reading.identities
        guard let index = identities.firstIndex(where: { $0.arrangementKey == move.item }) else { return false }
        let pairsIntact = [Zone.alwaysHidden, .hidden].allSatisfy { zone in
            guard let divider = ControlItem.divider(of: zone),
                let extensionItem = ControlItem.extensionItem(of: zone),
                let dividerIndex = identities.firstIndex(of: .own(divider.identifier)),
                let extensionIndex = identities.firstIndex(of: .own(extensionItem.identifier))
            else { return true }
            if abs(dividerIndex - extensionIndex) == 1 { return true }
            // NookBar's filler may sit between the two, and nothing else: Hidden's own place for it, and either pair
            // when macOS or a ⌘-drag put it there (R4, R6 of SPEC-FURL-2026-11-24-004).
            return abs(dividerIndex - extensionIndex) == 2
                && ControlItem.allCases.contains { item in
                    guard item.isFiller, let index = identities.firstIndex(of: .own(item.identifier)) else {
                        return false
                    }
                    return index > min(dividerIndex, extensionIndex) && index < max(dividerIndex, extensionIndex)
                }
        }
        guard pairsIntact else { return false }
        let startScan: Int
        if let after = move.after {
            guard let anchor = anchorIndex(after, in: identities), index > anchor else { return false }
            startScan = anchor + 1
        } else {
            startScan = 0
        }
        return identities[startScan..<index].allSatisfy { identity in
            switch identity {
            case .system:
                true
            case .stable:
                LockedItems.isLocked(identity)
            case .own:
                // A divider, an extension or the icon is another slot; the filler, wherever it sits, is none (R4).
                (ControlItem(identity)?.isFiller ?? true) && identity.arrangementKey == nil
            case .temporary:
                false
            }
        }
    }

    /// Which zone control items need untrimmed 16 pt outer margins before executing `move` in `reading`
    /// (`SPEC-FURL-2026-11-25-001` R2): empty when `move` is already landed or drops onto `icon` or another app's item;
    /// the Always hidden pair plus `firstControl` when `move.after == nil` and `identities[0]` is a zone control; and
    /// the Always hidden pair plus `targetControl` when `move.after` closes Always hidden into an empty Hidden zone.
    public static func untrimmedControls(for move: ItemMove, in reading: MenuBarReading) -> Set<ControlItem> {
        let identities = reading.identities
        guard !identities.isEmpty, !landed(move, in: reading) else { return [] }
        switch move.after {
        case .item, .control(.icon):
            return []
        case nil:
            guard let first = ControlItem(identities[0]), ControlItem.zoneControls.contains(first) else { return [] }
            return [.alwaysHiddenDivider, .alwaysHiddenExtension, first]
        case .control:
            guard let anchor = anchorIndex(move.after, in: identities), anchor + 1 < identities.count,
                let target = ControlItem(identities[anchor + 1]), ControlItem.zoneControls.contains(target)
            else { return [] }
            return [.alwaysHiddenDivider, .alwaysHiddenExtension, target]
        }
    }

    /// Where `anchor` sits: the item, the icon, or the right item of the pair that closes a zone.
    static func anchorIndex(_ anchor: ItemMove.Anchor?, in identities: [ItemIdentity]) -> Int? {
        switch anchor {
        case nil:
            return nil
        case .item(let key):
            return identities.firstIndex { $0.arrangementKey == key }
        case .control(let control):
            guard let zone = control.zone else { return identities.firstIndex(of: .own(control.identifier)) }
            let pair = [ControlItem.divider(of: zone), ControlItem.extensionItem(of: zone)].compactMap { $0 }
            return pair.compactMap { identities.firstIndex(of: .own($0.identifier)) }.max()
        }
    }
}
