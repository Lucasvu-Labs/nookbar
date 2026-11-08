/// Which zone each item is in, by key, in order inside each zone from left to right (PROF-01). A key sits in one zone
/// at most; a saved key whose app is not running keeps its place.
public struct Arrangement: Hashable, Sendable {
    public private(set) var visible: [ItemKey]
    public private(set) var hidden: [ItemKey]
    public private(set) var alwaysHidden: [ItemKey]

    /// A key listed twice keeps only its first place, reading Visible, Hidden, then Always hidden.
    public init(visible: [ItemKey] = [], hidden: [ItemKey] = [], alwaysHidden: [ItemKey] = []) {
        var seen: Set<ItemKey> = []
        self.visible = visible.filter { seen.insert($0).inserted }
        self.hidden = hidden.filter { seen.insert($0).inserted }
        self.alwaysHidden = alwaysHidden.filter { seen.insert($0).inserted }
    }

    public func keys(in zone: Zone) -> [ItemKey] {
        switch zone {
        case .visible: visible
        case .hidden: hidden
        case .alwaysHidden: alwaysHidden
        }
    }

    public func zone(of key: ItemKey) -> Zone? {
        Zone.allCases.first { keys(in: $0).contains(key) }
    }

    /// The arrangement to reach when `present` items are in the bar: `self`'s keys where they are, and each present key
    /// that `self` lacks first in `newItemZone`, unless `self` knows its app by a key of the other form (the bundle
    /// alone, or `<bundle>/<name>`); then it goes right after that key, the first one reading Visible, Hidden, then
    /// Always hidden.
    public func target(present: [ItemKey], newItemZone: Zone = .hidden) -> Arrangement {
        var result = self
        var newcomers: [ItemKey] = []
        let known = Zone.allCases.flatMap(keys(in:))
        for key in present where result.zone(of: key) == nil {
            let otherForm = known.first {
                $0.bundleIdentifier == key.bundleIdentifier && ($0.name == nil) != (key.name == nil)
            }
            if let otherForm, let zone = result.zone(of: otherForm) {
                result.update(zone) { keys in
                    // After the other form and the app's keys already placed behind it, so they keep their order.
                    var index = (keys.firstIndex(of: otherForm) ?? keys.endIndex - 1) + 1
                    while index < keys.endIndex, keys[index].bundleIdentifier == key.bundleIdentifier {
                        index += 1
                    }
                    keys.insert(key, at: index)
                }
            } else {
                newcomers.append(key)
            }
        }
        result.update(newItemZone) { $0.insert(contentsOf: newcomers, at: 0) }
        return result
    }

    private mutating func update(_ zone: Zone, _ change: (inout [ItemKey]) -> Void) {
        switch zone {
        case .visible: change(&visible)
        case .hidden: change(&hidden)
        case .alwaysHidden: change(&alwaysHidden)
        }
    }
}

extension Arrangement: Codable {
    private enum CodingKeys: String, CodingKey {
        case visible, hidden, alwaysHidden
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            visible: try container.decodeIfPresent([ItemKey].self, forKey: .visible) ?? [],
            hidden: try container.decodeIfPresent([ItemKey].self, forKey: .hidden) ?? [],
            alwaysHidden: try container.decodeIfPresent([ItemKey].self, forKey: .alwaysHidden) ?? []
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(visible, forKey: .visible)
        try container.encode(hidden, forKey: .hidden)
        try container.encode(alwaysHidden, forKey: .alwaysHidden)
    }
}

/// One ⌘-drag: drop `item` right of `after`, or at the far left when `after` is nil.
public struct ItemMove: Equatable, Sendable {
    public enum Anchor: Hashable, Sendable {
        case item(ItemKey)
        case control(ControlItem)
    }

    public let item: ItemKey
    public let after: Anchor?

    public init(item: ItemKey, after: Anchor?) {
        self.item = item
        self.after = after
    }
}

/// Why the planner, or reading an arrangement, refuses.
public enum PlanRefusal: Error, Equatable, Sendable {
    /// An item that is not a system item is known only by its position (ADR-FURL-2026-11-06-001).
    case temporaryItems
    /// A divider of NookBar's is not in the bar.
    case controlsMissing
    /// The always-hidden divider is right of the hidden divider, or the icon is left of the hidden divider.
    case controlsOutOfOrder
    /// The reading was taken while a zone was collapsed or changing, so that zone's items are out of it (HIDE-31).
    case zonesCollapsed
}

/// The fewest drags from the bar as it is to an arrangement (HIDE-32, PROF-07).
public enum ArrangementPlanner {
    /// The arrangement the bar shows now, from its identities left to right: items left of the always-hidden divider
    /// are always hidden, items between the dividers hidden, the rest visible. System items are left out. `zonesShown`
    /// is the reading's own (`MenuBarReading.zonesShown`), with no default, so that no caller forgets it: a reading
    /// taken while a zone was collapsed is refused with `zonesCollapsed`.
    public static func read(_ current: [ItemIdentity], zonesShown: Bool) -> Result<Arrangement, PlanRefusal> {
        bar(from: current, zonesShown: zonesShown).map { bar in
            var lists: [Zone: [ItemKey]] = [:]
            for case .item(let key) in bar.slots {
                if let zone = bar.zones[key] {
                    lists[zone, default: []].append(key)
                }
            }
            return Arrangement(
                visible: lists[.visible] ?? [], hidden: lists[.hidden] ?? [], alwaysHidden: lists[.alwaysHidden] ?? [])
        }
    }

    /// The moves that turn `current` into `target`. Items on a longest common subsequence stay; every other item is
    /// dropped right of its new left neighbour, in target order. Order counts only inside Visible: an item entering
    /// Hidden or Always hidden goes first in it, and items already there keep their order. NookBar's own items and
    /// system items never move.
    public static func moves(
        from current: [ItemIdentity], to target: Arrangement, zonesShown: Bool
    ) -> Result<[ItemMove], PlanRefusal> {
        bar(from: current, zonesShown: zonesShown).map { bar in
            // Items the target does not name stay where they are, out of the plan.
            let slots = bar.slots.filter { slot in
                guard case .item(let key) = slot else { return true }
                return target.zone(of: key) != nil
            }
            let items = slots.compactMap { slot -> ItemKey? in
                if case .item(let key) = slot { key } else { nil }
            }
            func hiddenSlots(_ zone: Zone) -> [Slot] {
                let entering = target.keys(in: zone).filter { bar.zones[$0].map { $0 != zone } ?? false }
                let staying = items.filter { target.zone(of: $0) == zone && bar.zones[$0] == zone }
                return (entering + staying).map(Slot.item)
            }
            var desired = hiddenSlots(.alwaysHidden) + [.control(.alwaysHiddenDivider)]
            desired += hiddenSlots(.hidden) + [.control(.hiddenDivider)]
            if bar.hasIcon {
                desired.append(.control(.icon))
            }
            desired += target.visible.filter { bar.zones[$0] != nil }.map(Slot.item)

            let kept = commonSubsequence(slots, desired)
            return desired.enumerated().compactMap { index, slot in
                guard case .item(let key) = slot, !kept.contains(slot) else { return nil }
                return ItemMove(item: key, after: index == 0 ? nil : desired[index - 1].anchor)
            }
        }
    }

    /// One place in the bar that the plan may name: another app's item, or one of NookBar's controls.
    private enum Slot: Hashable {
        case item(ItemKey)
        case control(ControlItem)

        var anchor: ItemMove.Anchor {
            switch self {
            case .item(let key): .item(key)
            case .control(let control): .control(control)
            }
        }
    }

    /// The bar left to right, with the zone each item is in now.
    private struct Bar {
        var slots: [Slot]
        var zones: [ItemKey: Zone]
        var hasIcon: Bool
    }

    private static func bar(from current: [ItemIdentity], zonesShown: Bool) -> Result<Bar, PlanRefusal> {
        guard zonesShown else { return .failure(.zonesCollapsed) }
        var slots: [Slot] = []
        for identity in current {
            switch identity {
            case .temporary: return .failure(.temporaryItems)
            case .stable(let key):
                // macOS does not let a locked item move, so the plan leaves it where it is (HIDE-12).
                if !LockedItems.isLocked(identity) {
                    slots.append(.item(key))
                }
            case .own:
                // An extension sits against its divider and never moves; the dividers mark the zones.
                guard let control = ControlItem(identity), !control.isExtension else { continue }
                slots.append(.control(control))
            case .system: continue
            }
        }
        guard let alwaysHiddenDivider = slots.firstIndex(of: .control(.alwaysHiddenDivider)),
            let hiddenDivider = slots.firstIndex(of: .control(.hiddenDivider))
        else { return .failure(.controlsMissing) }
        let icon = slots.firstIndex(of: .control(.icon))
        guard alwaysHiddenDivider < hiddenDivider, icon.map({ $0 > hiddenDivider }) ?? true else {
            return .failure(.controlsOutOfOrder)
        }
        var zones: [ItemKey: Zone] = [:]
        for (index, slot) in slots.enumerated() {
            guard case .item(let key) = slot else { continue }
            zones[key] = index < alwaysHiddenDivider ? .alwaysHidden : index < hiddenDivider ? .hidden : .visible
        }
        return .success(Bar(slots: slots, zones: zones, hasIcon: icon != nil))
    }

    /// The slots of a longest common subsequence of `first` and `second`, in which NookBar's controls weigh more than
    /// every item together, so they are always kept and never moved. Each slot appears at most once in each list.
    private static func commonSubsequence(_ first: [Slot], _ second: [Slot]) -> Set<Slot> {
        let controlWeight = first.count + 1
        func weight(_ slot: Slot) -> Int {
            if case .control = slot { controlWeight } else { 1 }
        }
        var table = Array(repeating: Array(repeating: 0, count: second.count + 1), count: first.count + 1)
        for i in first.indices.reversed() {
            for j in second.indices.reversed() {
                table[i][j] =
                    first[i] == second[j]
                    ? weight(first[i]) + table[i + 1][j + 1] : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var kept: Set<Slot> = []
        var (i, j) = (0, 0)
        while i < first.count, j < second.count {
            if first[i] == second[j] {
                kept.insert(first[i])
                (i, j) = (i + 1, j + 1)
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return kept
    }
}
