import Foundation

/// The zones rules hold shown (RULE-09, D3 of slice 9): one lease per zone or item, which several rules share and which
/// ends at the latest end any of them asked for. An item's lease holds the zone the last reading placed it in; nothing
/// is ever dragged for it (Q1). Leases live in memory only, so none survives quitting or a crash (INV5).
public struct RevealLeases: Equatable, Sendable {
    public enum Target: Hashable, Sendable {
        case zone(Zone)
        case item(ItemKey)
    }

    public struct Lease: Equatable, Sendable {
        public var zone: Zone
        public var end: Date

        public init(zone: Zone, end: Date) {
            self.zone = zone
            self.end = end
        }
    }

    /// What `add` did to the lease of its target.
    public enum Change: Equatable, Sendable {
        case began
        /// The lease was there; its end is the later of the two.
        case extended
        /// An item's lease whose item is in another zone now: the old zone's hold ends and the new one's begins.
        case moved(from: Zone)
    }

    public private(set) var leases: [Target: Lease] = [:]

    public init() {}

    public var count: Int {
        leases.count
    }

    /// When the next lease ends.
    public var nextEnd: Date? {
        leases.values.map(\.end).min()
    }

    /// Asks to hold `zone` for `target` until `end`; a lease already there keeps the later end.
    @discardableResult
    public mutating func add(_ target: Target, zone: Zone, until end: Date) -> Change {
        guard let lease = leases[target] else {
            leases[target] = Lease(zone: zone, end: end)
            return .began
        }
        leases[target] = Lease(zone: zone, end: max(lease.end, end))
        return lease.zone == zone ? .extended : .moved(from: lease.zone)
    }

    /// Ends every lease whose end has come at `date`, and returns their targets.
    public mutating func expire(at date: Date) -> [Target] {
        let ended = leases.filter { $0.value.end <= date }.map(\.key)
        for target in ended {
            leases[target] = nil
        }
        return ended
    }

    /// Ends the leases of items that `present`, the keys of the last reading with every zone shown, lacks (R6.d).
    public mutating func drop(itemsMissingFrom present: Set<ItemKey>) -> [Target] {
        let gone = leases.keys.filter { target in
            if case .item(let key) = target {
                return !present.contains(key)
            }
            return false
        }
        for target in gone {
            leases[target] = nil
        }
        return gone
    }

    /// Ends one lease, as when the user's collapse ended the zone's hold.
    public mutating func remove(_ target: Target) {
        leases[target] = nil
    }

    /// Ends every lease, as NookBar does when it quits or its rules stop.
    public mutating func removeAll() -> [Target] {
        let all = Array(leases.keys)
        leases.removeAll()
        return all
    }
}
