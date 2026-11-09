/// One change the user makes in Settings › Menu Bar's arrangement (HIDE-01, R1): applied, in order, to the bar as
/// NookBar reads it when the run starts, so that an item the user moved by hand meanwhile stays where they put it.
public enum ArrangementEdit: Equatable, Sendable {
    /// The item goes first in `zone`: right of the icon for Visible, right of the zone's divider pair otherwise.
    case move(ItemKey, to: Zone)
    /// One place to the left inside Visible.
    case left(ItemKey)
    /// One place to the right inside Visible.
    case right(ItemKey)

    /// The item the edit moves.
    public var key: ItemKey {
        switch self {
        case .move(let key, _), .left(let key), .right(let key): key
        }
    }
}

extension Arrangement {
    /// Every key, Visible first, then Hidden, then Always hidden.
    public var allKeys: [ItemKey] {
        visible + hidden + alwaysHidden
    }

    public func contains(_ key: ItemKey) -> Bool {
        zone(of: key) != nil
    }

    /// The arrangement without `keys`.
    public func removing(_ keys: Set<ItemKey>) -> Arrangement {
        Arrangement(
            visible: visible.filter { !keys.contains($0) }, hidden: hidden.filter { !keys.contains($0) },
            alwaysHidden: alwaysHidden.filter { !keys.contains($0) })
    }

    /// The saved arrangement after a reading that showed `observed` (HIDE-19, PROF-01): each zone holds `observed`'s keys
    /// in its order, then this arrangement's keys that `observed` lacks, in their order, as items of apps that are not
    /// running keep their zone.
    public func recorded(_ observed: Arrangement) -> Arrangement {
        let seen = Set(observed.allKeys)
        func zone(_ zone: Zone) -> [ItemKey] {
            observed.keys(in: zone) + keys(in: zone).filter { !seen.contains($0) }
        }
        return Arrangement(visible: zone(.visible), hidden: zone(.hidden), alwaysHidden: zone(.alwaysHidden))
    }

    /// The arrangement after `edit`; unchanged when the edit names a key it does not hold, or moves past an end.
    public func applying(_ edit: ArrangementEdit) -> Arrangement {
        switch edit {
        case .move(let key, let zone):
            guard contains(key) else { return self }
            var lists = Zone.allCases.map { zone in keys(in: zone).filter { $0 != key } }
            let index = Zone.allCases.firstIndex(of: zone) ?? 0
            lists[index].insert(key, at: 0)
            return Arrangement(visible: lists[0], hidden: lists[1], alwaysHidden: lists[2])
        case .left(let key):
            guard let index = visible.firstIndex(of: key), index > 0 else { return self }
            var order = visible
            order.swapAt(index, index - 1)
            return Arrangement(visible: order, hidden: hidden, alwaysHidden: alwaysHidden)
        case .right(let key):
            guard let index = visible.firstIndex(of: key), index < visible.count - 1 else { return self }
            var order = visible
            order.swapAt(index, index + 1)
            return Arrangement(visible: order, hidden: hidden, alwaysHidden: alwaysHidden)
        }
    }

    /// The arrangement after each of `edits`, in order.
    public func applying(_ edits: [ArrangementEdit]) -> Arrangement {
        edits.reduce(self) { $0.applying($1) }
    }
}

/// What a run of NookBar's arranging moves toward (R1, R2, R4).
public enum ArrangeJob: Equatable, Sendable {
    /// The user's edits in Settings, applied to the bar read when the run starts.
    case apply([ArrangementEdit])
    /// New items, into the zone for new items (HIDE-07).
    case place([ItemKey])
    /// Back to the saved layout (HIDE-22).
    case restore
    /// No drag: the bar as it is becomes the saved layout (HIDE-22's Keep This Layout).
    case keep

    public enum Kind: String, CaseIterable, Sendable {
        case settings
        case placement
        case restore
        case keep
    }

    public var kind: Kind {
        switch self {
        case .apply: .settings
        case .place: .placement
        case .restore: .restore
        case .keep: .keep
        }
    }

    /// Whether the run drags, and so needs Accessibility and macOS's leave to post events.
    public var drags: Bool {
        self != .keep
    }
}

/// Why a run of arranging was refused before its first drag, or stopped after it (R1, R4, R5, R6).
public enum ArrangeReason: Equatable, Sendable {
    /// Accessibility is not granted, or macOS does not let NookBar post events.
    case noAccessibility
    /// An item that is not a system item is known only by its position.
    case temporaryItems
    /// NookBar's icon or a divider is not in the reading.
    case controlsMissing
    /// NookBar's dividers or icon are out of order in the reading.
    case controlsOutOfOrder
    /// `ZonesController` flags a problem, or could not show every zone.
    case zonesProblem
    /// The reading was not complete, or the main display's menu bar was off screen.
    case incompleteReading
    /// Two readings 300 ms apart never agreed on the frames.
    case menuBarMoving
    /// Restore without a saved layout.
    case noLayout
    case blocked(DragBlock)
    /// The item or its anchor is not in the reading taken just before its drag.
    case notFound
    /// Two passes did not reach the target.
    case notReached
    /// A Space change, an error or quit released the drag under way (HIDE-25).
    case interrupted

    /// The reason in case names, for the log and Copy Diagnostics.
    public var name: String {
        switch self {
        case .noAccessibility: "no-accessibility"
        case .temporaryItems: "temporary-items"
        case .controlsMissing: "controls-missing"
        case .controlsOutOfOrder: "controls-out-of-order"
        case .zonesProblem: "zones-problem"
        case .incompleteReading: "incomplete-reading"
        case .menuBarMoving: "menu-bar-moving"
        case .noLayout: "no-layout"
        case .blocked(let block): "blocked " + block.rawValue
        case .notFound: "not-found"
        case .notReached: "not-reached"
        case .interrupted: "interrupted"
        }
    }

    /// The planner's refusal as a reason.
    public init(_ refusal: PlanRefusal) {
        switch refusal {
        case .temporaryItems: self = .temporaryItems
        case .controlsMissing: self = .controlsMissing
        case .controlsOutOfOrder: self = .controlsOutOfOrder
        case .zonesCollapsed: self = .zonesProblem
        }
    }
}

/// How a run of arranging ended.
public enum ArrangeResult: Equatable, Sendable {
    /// The last reading matches the target, after `drags` drags.
    case done(drags: Int)
    /// Nothing was posted.
    case refused(ArrangeReason)
    /// It stopped after `drags` drags; the bar may be away from the target.
    case failed(ArrangeReason, drags: Int)

    /// The result in case names and numbers, for the log and Copy Diagnostics (DIAG-03).
    public var logDescription: String {
        switch self {
        case .done(let drags): "done after \(drags) \(drags == 1 ? "drag" : "drags")"
        case .refused(let reason): "refused: \(reason.name)"
        case .failed(let reason, let drags): "failed: \(reason.name) after \(drags) \(drags == 1 ? "drag" : "drags")"
        }
    }
}
