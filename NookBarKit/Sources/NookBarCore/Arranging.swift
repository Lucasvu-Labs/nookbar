import Foundation

/// One change the user makes in Settings › Menu Bar's arrangement (HIDE-01, R1): applied, in order, to the bar as
/// NookBar reads it when the run starts, so that an item the user moved by hand meanwhile stays where they put it.
public enum ArrangementEdit: Equatable, Sendable {
    /// The item goes first in `zone`: right of the icon for Visible, right of the zone's divider pair otherwise.
    case move(ItemKey, to: Zone)
    /// One place to the left inside its zone.
    case left(ItemKey)
    /// One place to the right inside its zone.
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
            guard contains(key) || key.isOwnItem else { return self }
            var lists = Zone.allCases.map { zone in keys(in: zone).filter { $0 != key } }
            let index = Zone.allCases.firstIndex(of: zone) ?? 0
            lists[index].insert(key, at: 0)
            return Arrangement(visible: lists[0], hidden: lists[1], alwaysHidden: lists[2])
        case .left(let key):
            return swapping(key, delta: -1)
        case .right(let key):
            return swapping(key, delta: 1)
        }
    }

    private func swapping(_ key: ItemKey, delta: Int) -> Arrangement {
        guard let targetZone = zone(of: key) else { return self }
        let order = keys(in: targetZone)
        guard let index = order.firstIndex(of: key),
            order.indices.contains(index + delta)
        else { return self }
        var copy = self
        copy.update(targetZone) { $0.swapAt(index, index + delta) }
        return copy
    }

    /// The arrangement after each of `edits`, in order.
    public func applying(_ edits: [ArrangementEdit]) -> Arrangement {
        edits.reduce(self) { $0.applying($1) }
    }
}

/// A profile New Profile makes from the bar as it is (PROF-01, R1 of slice 8): its name, already checked, and symbol.
public struct ProfileDraft: Equatable, Sendable {
    public var name: String
    public var symbol: String

    public init(name: String, symbol: String) {
        self.name = name
        self.symbol = symbol
    }
}

/// What a run of NookBar's arranging moves toward (R1, R2, R4; slice 8's profiles, R1, R2, R5 to R7).
public enum ArrangeJob: Equatable, Sendable {
    /// The user's edits in Settings, applied to the bar read when the run starts.
    case apply([ArrangementEdit])
    /// New items, into the zone for new items (HIDE-07).
    case place([ItemKey])
    /// Back to the saved layout (HIDE-22), which also ends Focus Mode and Clean Setup.
    case restore
    /// No drag: the bar as it is becomes the saved layout (HIDE-22's Keep This Layout).
    case keep
    /// To the profile with this ID, which is in use once the last reading matches it (PROF-02, PROF-07).
    case switchTo(UUID)
    /// The active profile with only its Focus Mode list visible (HIDE-14).
    case focusMode
    /// Every movable item into Always Hidden (HIDE-15).
    case cleanSetup
    /// No drag: the bar as it is becomes a new profile, which is in use (PROF-01, New Profile).
    case capture(ProfileDraft)
    /// Back to the locked profile in use after the user moved an item (PROF-06).
    case moveBack
    /// Visible items under a display's notch, first into Hidden (HIDE-08, R2 of slice 10).
    case notch([ItemKey])

    /// Repairs separated or out-of-order divider and extension controls back into place next to the icon.
    case repairControls

    public enum Kind: String, CaseIterable, Sendable {
        case settings
        case placement
        case restore
        case keep
        case profile
        case focusMode = "focus-mode"
        case cleanSetup = "clean-setup"
        case newProfile = "new-profile"
        case moveBack = "move-back"
        case notch
        case repair
    }

    public var kind: Kind {
        switch self {
        case .apply: .settings
        case .place: .placement
        case .restore: .restore
        case .keep: .keep
        case .switchTo: .profile
        case .focusMode: .focusMode
        case .cleanSetup: .cleanSetup
        case .capture: .newProfile
        case .moveBack: .moveBack
        case .notch: .notch
        case .repairControls: .repair
        }
    }

    /// Whether the run drags, and so needs Accessibility and macOS's leave to post events.
    public var drags: Bool {
        switch self {
        case .keep, .capture: false
        default: true
        }
    }
}

/// Why NookBar does not try to move the items it found under a notch (HIDE-08, R2 and R7 of slice 10), for the log.
public enum NotchHold: String, CaseIterable, Sendable {
    /// A Debug or measure copy that records its drags.
    case recording
    case noAccessibility = "no-accessibility"
    /// macOS does not let NookBar post events while Accessibility is allowed.
    case cannotPost = "cannot-post"
    /// The profile in use is locked (PROF-06).
    case locked
    /// Focus Mode or Clean Setup is on.
    case modeOn = "mode-on"
    /// The bar is away from the saved layout (HIDE-22).
    case unsettled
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
    /// The profile in use is locked, so Settings may not arrange it (PROF-06).
    case locked
    /// Focus Mode or Clean Setup is on, so Settings may not arrange the profile (R6 of slice 8).
    case modeOn
    /// The user pressed Stop (PROF-07).
    case cancelled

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
        case .locked: "locked"
        case .modeOn: "mode-on"
        case .cancelled: "cancelled"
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
