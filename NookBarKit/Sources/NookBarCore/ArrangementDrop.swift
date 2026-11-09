/// What dropping an item in Settings › Menu Bar's zones asks of the arrangement (SPEC-FURL-2026-11-09-009 R2): the
/// slice 5 edits that put the item there, which the planner then turns into the fewest ⌘-drags.
public enum ArrangementDrop {
    /// The edits that put `key` at `place` of `zone`: `place` counts the zone's items once the item is there, from 0 on
    /// the left, and matters only in Visible, since the other zones keep no order (HIDE-01). Nothing for a key the
    /// arrangement does not hold, or a drop that changes nothing.
    public static func edits(moving key: ItemKey, to zone: Zone, at place: Int?, in arrangement: Arrangement)
        -> [ArrangementEdit]
    {
        guard let from = arrangement.zone(of: key) else { return [] }
        guard zone == .visible else {
            return from == zone ? [] : [.move(key, to: zone)]
        }
        let visible = arrangement.keys(in: .visible)
        if from == .visible, let current = visible.firstIndex(of: key) {
            let target = min(max(place ?? visible.count - 1, 0), visible.count - 1)
            let steps = target - current
            return Array(repeating: steps > 0 ? ArrangementEdit.right(key) : .left(key), count: abs(steps))
        }
        // `move` puts the item first in Visible; each step right takes it one place on.
        let target = min(max(place ?? visible.count, 0), visible.count)
        return [.move(key, to: .visible)] + Array(repeating: ArrangementEdit.right(key), count: target)
    }

    /// The place of a drop in front of the item at `index` of a zone's items as Settings shows them, `nil` for a drop
    /// after the last one, once `key` leaves its own place in that zone.
    public static func place(before index: Int?, among keys: [ItemKey], moving key: ItemKey) -> Int {
        let end = keys.contains(key) ? keys.count - 1 : keys.count
        guard let index else { return end }
        if let current = keys.firstIndex(of: key), current < index {
            return index - 1
        }
        return min(index, end)
    }
}
