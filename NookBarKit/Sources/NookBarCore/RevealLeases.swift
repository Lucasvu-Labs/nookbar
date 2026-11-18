import Foundation

/// The zones rules hold shown (RULE-09, D3 of slice 9, SPEC-FURL-2026-11-18-003 R2): one lease per zone or item, which
/// several rules share and which ends at the latest end any of them asked for. Stateful `revertsWhenEnded` holds track
/// their owning `rule` ID at `.distantFuture` so ending one rule keeps any remaining active hold intact (`RULE-09`).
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
    private var ruleEnds: [Target: [UUID: Date]] = [:]
    private var anonymousEnds: [Target: Date] = [:]

    public init() {}

    public var count: Int {
        leases.count
    }

    /// When the next finite lease ends; `.distantFuture` holds never arm an expiry timer (`SPEC-003` R2).
    public var nextEnd: Date? {
        leases.values.map(\.end).filter { $0 < .distantFuture }.min()
    }

    /// Asks to hold `zone` for `target` until `end` (optionally attributed to `rule`); keeps the later end.
    @discardableResult
    public mutating func add(_ target: Target, zone: Zone, until end: Date, rule: UUID? = nil) -> Change {
        if let rule {
            let current = ruleEnds[target]?[rule] ?? .distantPast
            ruleEnds[target, default: [:]][rule] = max(current, end)
        } else {
            let current = anonymousEnds[target] ?? .distantPast
            anonymousEnds[target] = max(current, end)
        }
        guard let lease = leases[target] else {
            leases[target] = Lease(zone: zone, end: end)
            return .began
        }
        leases[target] = Lease(zone: zone, end: max(lease.end, end))
        return lease.zone == zone ? .extended : .moved(from: lease.zone)
    }

    /// Removes `rule`'s hold at `date`, returning any targets that have no remaining unexpired hold (`RULE-09`).
    public mutating func removeRule(_ rule: UUID, at date: Date) -> [Target] {
        var ended: [Target] = []
        for target in Array(leases.keys) where ruleEnds[target]?[rule] != nil {
            ruleEnds[target]?[rule] = nil
            if ruleEnds[target]?.isEmpty == true {
                ruleEnds[target] = nil
            }
            var candidates: [Date] = []
            if let anon = anonymousEnds[target], anon > date {
                candidates.append(anon)
            } else {
                anonymousEnds[target] = nil
            }
            if let perRule = ruleEnds[target] {
                let valid = perRule.filter { $0.value > date }
                ruleEnds[target] = valid.isEmpty ? nil : valid
                candidates.append(contentsOf: valid.values)
            }
            if let latest = candidates.max(), var current = leases[target] {
                current.end = latest
                leases[target] = current
            } else {
                leases[target] = nil
                ended.append(target)
            }
        }
        return ended
    }

    /// Ends every lease whose end has come at `date`, and returns their targets.
    public mutating func expire(at date: Date) -> [Target] {
        let ended = leases.filter { $0.value.end <= date }.map(\.key)
        for target in ended {
            leases[target] = nil
            ruleEnds[target] = nil
            anonymousEnds[target] = nil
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
            ruleEnds[target] = nil
            anonymousEnds[target] = nil
        }
        return gone
    }

    /// Ends one lease, as when the user's collapse ended the zone's hold.
    public mutating func remove(_ target: Target) {
        leases[target] = nil
        ruleEnds[target] = nil
        anonymousEnds[target] = nil
    }

    /// Ends every lease, as NookBar does when it quits or its rules stop.
    public mutating func removeAll() -> [Target] {
        let all = Array(leases.keys)
        leases.removeAll()
        ruleEnds.removeAll()
        anonymousEnds.removeAll()
        return all
    }
}
