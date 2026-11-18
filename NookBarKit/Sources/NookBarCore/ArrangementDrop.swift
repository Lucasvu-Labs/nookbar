/// What dropping an item in Settings › Menu Bar's zones asks of the arrangement (SPEC-FURL-2026-11-09-009 R2): the
/// slice 5 edits that put the item there, which the planner then turns into the fewest ⌘-drags.
public enum ArrangementDrop {
    /// The edits that put `key` at `place` of `zone`: `place` counts the zone's items once the item is there, from 0 on
    /// the left, across all three zones (Visible, Hidden, and Always hidden; SPEC-FURL-2026-11-16-005). Nothing for a
    /// key the arrangement does not hold, or a drop that changes nothing.
    public static func edits(moving key: ItemKey, to zone: Zone, at place: Int?, in arrangement: Arrangement)
        -> [ArrangementEdit]
    {
        let from = arrangement.zone(of: key)
        guard from != nil || key.isOwnItem else { return [] }
        let destination = arrangement.keys(in: zone)
        if from == zone, let current = destination.firstIndex(of: key) {
            guard let place else { return [] }
            let target = min(max(place, 0), max(destination.count - 1, 0))
            let steps = target - current
            return Array(repeating: steps > 0 ? ArrangementEdit.right(key) : .left(key), count: abs(steps))
        }
        if zone == .visible {
            let target = min(max(place ?? destination.count, 0), destination.count)
            return [.move(key, to: .visible)] + Array(repeating: ArrangementEdit.right(key), count: target)
        }
        var result: [ArrangementEdit] = [.move(key, to: zone)]
        if let place {
            let target = min(max(place, 0), destination.count)
            if target > 0 {
                result += Array(repeating: ArrangementEdit.right(key), count: target)
            }
        }
        return result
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
