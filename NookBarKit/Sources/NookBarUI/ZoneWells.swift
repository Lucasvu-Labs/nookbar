import AppKit
import NookBarCore
import Observation
import SwiftUI

/// One chip of Settings › Menu Bar's zones (SPEC-FURL-2026-11-09-009 R1).
public struct WellChip: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Another app's item with a stable key, which may be dragged.
        case item(ItemKey)
        /// One of macOS's own items, which stays where macOS puts it.
        case system(Int)
        /// One of the user's spacers, which the user ⌘-drags.
        case spacer(UUID)
        /// Where new items go (HIDE-07).
        case newItems
    }

    public var kind: Kind
    /// The app's name and the item's own name, for the chip's help and VoiceOver; never logged.
    public var appName: String
    public var itemName: String?
    public var bundleIdentifier: String?

    public var id: String {
        switch kind {
        case .item(let key): "item:" + key.text
        case .system(let position): "system:\(position)"
        case .spacer(let id): "spacer:" + id.uuidString
        case .newItems: "new-items"
        }
    }

    public var isDraggable: Bool {
        switch kind {
        case .item, .newItems: true
        case .system, .spacer: false
        }
    }
}

/// What a chip carries while it is dragged: an item's key, the New items marker, or a spacer from the Palette.
public enum WellPayload {
    public static let newItems = "nookbar:new-items"
    public static let spacer = "nookbar:spacer"
    static let itemPrefix = "nookbar:item:"

    public static func item(_ key: ItemKey) -> String {
        itemPrefix + key.text
    }

    public static func key(of payload: String) -> ItemKey? {
        guard payload.hasPrefix(itemPrefix) else { return nil }
        return ItemKey(text: String(payload.dropFirst(itemPrefix.count)))
    }
}

/// The model of Settings › Menu Bar's zones (SPEC-FURL-2026-11-09-009 R1–R4): the chips of each zone from the last full
/// reading and the edits waiting, and what a drop does.
@Observable
public final class ZoneWellsModel {
    /// Set after a spacer dropped outside Always Hidden: the user ⌘-drags it into place (Q4).
    public private(set) var spacerToPlace = false

    @ObservationIgnored let layout: LayoutController
    @ObservationIgnored private let ownItems: OwnItemsController?

    public init(layout: LayoutController, ownItems: OwnItemsController?) {
        self.layout = layout
        self.ownItems = ownItems
    }

    /// Whether item chips may be dropped now: NookBar may drag, is not moving items (R3), and the profile in use is
    /// neither locked nor in a mode (R5, R6 of slice 8).
    public var acceptsItems: Bool {
        guard layout.canDrag, layout.editBlock == nil else { return false }
        if case .running = layout.activity { return false }
        return true
    }

    /// The identifier every spacer of the user's starts with.
    static let spacerPrefix = ItemIdentity.ownIdentifierPrefix + OwnItemKind.spacer.rawValue + "."

    /// The chips of `zone`, left to right: New items first in its zone, then the zone's items as the editor has them,
    /// then the user's spacers there and, in Visible, macOS's own items (R1).
    public func chips(in zone: Zone) -> [WellChip] {
        var chips: [WellChip] = []
        if layout.newItemZone == zone {
            chips.append(WellChip(kind: .newItems, appName: ""))
        }
        chips += layout.rows(in: zone).map { row in
            WellChip(
                kind: .item(row.key), appName: row.appName, itemName: row.itemName,
                bundleIdentifier: row.key.bundleIdentifier)
        }
        guard let reading = layout.lastFullReading else { return chips }
        let identities = reading.identities
        guard let alwaysHidden = identities.firstIndex(of: .own(ControlItem.alwaysHiddenDivider.identifier)),
            let hidden = identities.firstIndex(of: .own(ControlItem.hiddenDivider.identifier)), alwaysHidden < hidden
        else { return chips }
        func zoneAt(_ index: Int) -> Zone {
            index < alwaysHidden ? .alwaysHidden : index < hidden ? .hidden : .visible
        }
        for (index, identity) in identities.enumerated() where zoneAt(index) == zone {
            switch identity {
            case .own(let identifier) where identifier.hasPrefix(Self.spacerPrefix):
                if let id = UUID(uuidString: String(identifier.dropFirst(Self.spacerPrefix.count))) {
                    chips.append(WellChip(kind: .spacer(id), appName: "NookBar"))
                }
            case .system(let position) where zone == .visible:
                chips.append(WellChip(kind: .system(position), appName: reading.items[index].appName))
            default:
                break
            }
        }
        return chips
    }

    /// The chip's menu (R2, R3): another zone, or one place left or right in Visible, as a drop would; so that the zones
    /// can be arranged without dragging, with the keyboard or VoiceOver.
    public func move(_ key: ItemKey, to zone: Zone) {
        guard acceptsItems else { return }
        layout.move(key, to: zone)
    }

    public func moveLeft(_ key: ItemKey) {
        guard acceptsItems else { return }
        layout.moveLeft(key)
    }

    public func moveRight(_ key: ItemKey) {
        guard acceptsItems else { return }
        layout.moveRight(key)
    }

    /// A drop of `payload` in `zone`, in front of the chip at `index` of that zone, or after the last one (R2, R4).
    @discardableResult
    public func drop(_ payload: String, in zone: Zone, before index: Int?) -> Bool {
        if payload == WellPayload.newItems {
            layout.newItemZone = zone
            return true
        }
        if payload == WellPayload.spacer {
            guard let ownItems else { return false }
            _ = ownItems.addSpacer()
            spacerToPlace = zone != .alwaysHidden
            return true
        }
        guard acceptsItems, let key = WellPayload.key(of: payload), let arrangement = layout.editorArrangement else {
            return false
        }
        let keys = arrangement.keys(in: zone)
        // Chips before the items (New items) do not count as places among the items.
        let itemIndex = index.map { chipIndex in
            chips(in: zone).prefix(chipIndex).count { if case .item = $0.kind { true } else { false } }
        }
        let place = ArrangementDrop.place(before: itemIndex, among: keys, moving: key)
        let edits = ArrangementDrop.edits(moving: key, to: zone, at: place, in: arrangement)
        for edit in edits {
            switch edit {
            case .move(let key, let zone): layout.move(key, to: zone)
            case .left(let key): layout.moveLeft(key)
            case .right(let key): layout.moveRight(key)
            }
        }
        return !edits.isEmpty
    }
}
