import CoreGraphics
import Foundation

/// One position in the menu bar, left to right: another app's item or one of Furl's own.
public enum ArrangementSlot: Hashable, Sendable {
    case item(String)
    case control(ControlItem)
}

/// Which zone each item is in, and the order inside each zone from left to right.
public struct Arrangement: Hashable, Sendable, Codable {
    public var visible: [String]
    public var hidden: [String]
    public var alwaysHidden: [String]

    public init(visible: [String] = [], hidden: [String] = [], alwaysHidden: [String] = []) {
        self.visible = visible
        self.hidden = hidden
        self.alwaysHidden = alwaysHidden
    }

    public subscript(zone: MenuBarZone) -> [String] {
        get {
            switch zone {
            case .visible: visible
            case .hidden: hidden
            case .alwaysHidden: alwaysHidden
            }
        }
        set {
            switch zone {
            case .visible: visible = newValue
            case .hidden: hidden = newValue
            case .alwaysHidden: alwaysHidden = newValue
            }
        }
    }

    public var allItems: [String] { alwaysHidden + hidden + visible }

    public func zone(of id: String) -> MenuBarZone? {
        MenuBarZone.allCases.first { self[$0].contains(id) }
    }

    public mutating func remove(_ id: String) {
        for zone in MenuBarZone.allCases { self[zone].removeAll { $0 == id } }
    }

    /// Moves an item into `zone` at `index` (clamped), from wherever it was.
    public mutating func move(_ id: String, to zone: MenuBarZone, at index: Int) {
        remove(id)
        var list = self[zone]
        list.insert(id, at: min(max(index, 0), list.count))
        self[zone] = list
    }

    /// Only the items in `present`, in the same order.
    public func keeping(_ present: Set<String>) -> Arrangement {
        Arrangement(
            visible: visible.filter(present.contains), hidden: hidden.filter(present.contains),
            alwaysHidden: alwaysHidden.filter(present.contains))
    }

    /// This arrangement for the items it holds, with `saved`'s items that are absent now kept at the end of their
    /// zones, so a profile does not forget apps that are not running.
    public func merged(keepingAbsentFrom saved: Arrangement) -> Arrangement {
        let here = Set(allItems)
        var result = self
        for zone in MenuBarZone.allCases {
            result[zone] += saved[zone].filter { !here.contains($0) }
        }
        return result
    }

    /// The whole menu bar left to right, with Furl's dividers and icon between the zones.
    public var slots: [ArrangementSlot] {
        alwaysHidden.map(ArrangementSlot.item) + [.control(.alwaysHiddenDivider)] + hidden.map(ArrangementSlot.item)
            + [.control(.hiddenDivider), .control(.master)] + visible.map(ArrangementSlot.item)
    }
}

/// One ⌘-drag: put the item right after `anchor`, or first when there is none.
public struct ItemMove: Equatable, Sendable {
    public let itemID: String
    public let anchor: ArrangementSlot?

    public init(itemID: String, anchor: ArrangementSlot?) {
        self.itemID = itemID
        self.anchor = anchor
    }
}

public enum ArrangementPlanner {
    /// Reads the arrangement from where items and Furl's own items sit. Items left of the always-hidden divider are
    /// always hidden, items between the dividers hidden, the rest visible.
    public static func read(items: [MenuBarItem], controls: [ControlItem: CGRect]) -> Arrangement {
        let alwaysHiddenEdge = controls[.alwaysHiddenDivider]?.midX ?? -.infinity
        let hiddenEdge = controls[.hiddenDivider]?.midX ?? alwaysHiddenEdge
        var arrangement = Arrangement()
        for item in items.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            let x = item.frame.midX
            if x < alwaysHiddenEdge {
                arrangement.alwaysHidden.append(item.id)
            } else if x < hiddenEdge {
                arrangement.hidden.append(item.id)
            } else {
                arrangement.visible.append(item.id)
            }
        }
        return arrangement
    }

    /// The arrangement to reach from a saved one: saved items in their order, items the profile does not know in
    /// `newItemZone` next to its divider, and fixed items (the clock, Control Center) visible where they are.
    public static func target(saved: Arrangement, present: [MenuBarItem], newItemZone: MenuBarZone) -> Arrangement {
        let presentIDs = Set(present.map(\.id))
        let fixed = Set(present.filter(\.isFixed).map(\.id))
        var target = Arrangement()
        for zone in MenuBarZone.allCases {
            target[zone] = saved[zone].filter { presentIDs.contains($0) && !fixed.contains($0) }
        }
        let known = Set(target.allItems)
        for item in present.sorted(by: { $0.frame.minX < $1.frame.minX }) where !known.contains(item.id) {
            if item.isFixed {
                target.visible.append(item.id)
            } else if newItemZone == .visible {
                target.visible.insert(item.id, at: 0)
            } else {
                target[newItemZone].append(item.id)
            }
        }
        // Fixed items stay at the right end, where macOS keeps them.
        target.visible = target.visible.filter { !fixed.contains($0) } + target.visible.filter { fixed.contains($0) }
        return target
    }

    /// The fewest drags from `current` to `target`: items on a longest common subsequence stay, every other
    /// item is dropped right of its new left neighbour, in target order. Furl's own items never move.
    public static func moves(from current: [ArrangementSlot], to target: [ArrangementSlot]) -> [ItemMove] {
        let targetSet = Set(target)
        let shared = current.filter { targetSet.contains($0) }
        let stay = Set(longestCommonSubsequence(shared, target))
        var moves: [ItemMove] = []
        for (index, slot) in target.enumerated() {
            guard case .item(let id) = slot, !stay.contains(slot), shared.contains(slot) else { continue }
            moves.append(ItemMove(itemID: id, anchor: index > 0 ? target[index - 1] : nil))
        }
        return moves
    }

    /// The menu bar as it stands, left to right: items and Furl's own items by their positions.
    public static func slots(items: [MenuBarItem], controls: [ControlItem: CGRect]) -> [ArrangementSlot] {
        let placed =
            items.map { (ArrangementSlot.item($0.id), $0.frame.minX) }
            + controls.map {
                (ArrangementSlot.control($0.key), $0.value.minX)
            }
        return placed.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Where to let go of `item` so it lands right of `anchor`, or first when there is none. Status items are
    /// laid out from the right, so lifting the item shifts everything left of it right by its width; the drop
    /// aims at the anchor's right half (or the first slot's left half) as they will be then.
    public static func dropPoint(moving item: MenuBarItem, anchor: ArrangementSlot?, frames: [ArrangementSlot: CGRect])
        -> CGPoint?
    {
        func lifted(_ frame: CGRect) -> CGRect {
            frame.minX < item.frame.minX ? frame.offsetBy(dx: item.frame.width, dy: 0) : frame
        }
        if let anchor {
            guard let frame = frames[anchor] else { return nil }
            let target = lifted(frame)
            return CGPoint(x: target.maxX - 2, y: target.midY)
        }
        guard let first = frames.filter({ $0.key != .item(item.id) }).min(by: { $0.value.minX < $1.value.minX }) else {
            return nil
        }
        let target = lifted(first.value)
        return CGPoint(x: target.minX + 2, y: target.midY)
    }

    /// Classic dynamic programming; Furl's own items count far more, so the subsequence always keeps them.
    static func longestCommonSubsequence(_ first: [ArrangementSlot], _ second: [ArrangementSlot]) -> [ArrangementSlot] {
        guard !first.isEmpty, !second.isEmpty else { return [] }
        func weight(_ slot: ArrangementSlot) -> Int {
            if case .control = slot { return 1_000 }
            return 1
        }
        var table = Array(repeating: Array(repeating: 0, count: second.count + 1), count: first.count + 1)
        for i in 1...first.count {
            for j in 1...second.count {
                table[i][j] =
                    first[i - 1] == second[j - 1]
                    ? table[i - 1][j - 1] + weight(first[i - 1]) : max(table[i - 1][j], table[i][j - 1])
            }
        }
        var result: [ArrangementSlot] = []
        var i = first.count
        var j = second.count
        while i > 0, j > 0 {
            if first[i - 1] == second[j - 1] {
                result.append(first[i - 1])
                i -= 1
                j -= 1
            } else if table[i - 1][j] >= table[i][j - 1] {
                i -= 1
            } else {
                j -= 1
            }
        }
        return result.reversed()
    }
}
