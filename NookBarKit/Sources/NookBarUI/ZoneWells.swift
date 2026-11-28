import AppKit
import NookBarCore
import Observation
import SwiftUI

/// One chip of Settings › Menu Bar's zones (SPEC-FURL-2026-11-09-009 R1).
public struct WellChip: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Another app's item with a stable key, which may be dragged.
        case item(ItemKey)
        /// A named system item locked in place by macOS (`LockedItems`), non-draggable yet visible in the strip.
        case locked(ItemKey)
        /// One of macOS's own items, which stays where macOS puts it.
        case system(Int)
        /// One of the user's spacers.
        case spacer(UUID)
        /// One of the user's item groups.
        case group(UUID)
        /// One of the user's enabled widgets.
        case widget(UUID)
        /// Where new items go (HIDE-07).
        case newItems
    }

    public var kind: Kind
    /// The app's name and the item's own name, for the chip's help and VoiceOver; never logged.
    public var appName: String
    public var itemName: String?
    public var bundleIdentifier: String?
    public var width: Double?
    public var spacerStyle: SpacerStyle
    public var symbol: String?

    public init(
        kind: Kind, appName: String, itemName: String? = nil, bundleIdentifier: String? = nil, width: Double? = nil,
        spacerStyle: SpacerStyle = .blank, symbol: String? = nil
    ) {
        self.kind = kind
        self.appName = appName
        self.itemName = itemName
        self.bundleIdentifier = bundleIdentifier
        self.width = width
        self.spacerStyle = spacerStyle
        self.symbol = symbol
    }

    /// Whether the chip stands for a menu bar item of an app or of macOS, not one of NookBar's spacers, groups or widgets
    /// nor the New items marker: what a zone card counts (R7 of SPEC-FURL-2026-11-28-001).
    public var isMenuBarItem: Bool {
        switch kind {
        case .item, .locked, .system: true
        case .spacer, .group, .widget, .newItems: false
        }
    }

    public var arrangementKey: ItemKey? {
        switch kind {
        case .item(let key): key
        case .spacer(let id): ItemKey.ownItem(.spacer, id: id)
        case .group(let id): ItemKey.ownItem(.group, id: id)
        case .widget(let id): ItemKey.ownItem(.widget, id: id)
        case .locked, .system, .newItems: nil
        }
    }

    public func picture(in pictures: [ItemKey: ItemPicture], system: [Int: ItemPicture]) -> ItemPicture? {
        switch kind {
        case .item(let key), .locked(let key): pictures[key]
        case .system(let position): system[position]
        case .spacer, .group, .widget, .newItems: nil
        }
    }

    public var id: String {
        switch kind {
        case .item(let key): "item:" + key.text
        case .locked(let key): "locked:" + key.text
        case .system(let position): "system:\(position)"
        case .spacer(let id): "spacer:" + id.uuidString
        case .group(let id): "group:" + id.uuidString
        case .widget(let id): "widget:" + id.uuidString
        case .newItems: "new-items"
        }
    }

    public var isImmovableSystemItem: Bool {
        switch kind {
        case .system, .locked: true
        case .item, .spacer, .group, .widget, .newItems: false
        }
    }

    public var isDraggable: Bool {
        switch kind {
        case .item, .spacer, .group, .widget, .newItems: true
        case .system, .locked: false
        }
    }
}

/// What a chip carries while it is dragged: an item's key, the New items marker, or a spacer from the Palette.
public enum WellPayload {
    public static let dragTypeIdentifier = "public.utf8-plain-text"
    public static let newItems = "nookbar:new-items"
    public static let spacer = "nookbar:spacer"
    public static let group = "nookbar:group"
    public static let widget = "nookbar:widget"
    static let itemPrefix = "nookbar:item:"

    public static func item(_ key: ItemKey) -> String {
        itemPrefix + key.text
    }

    public static func key(of payload: String) -> ItemKey? {
        guard payload.hasPrefix(itemPrefix) else { return nil }
        return ItemKey(text: String(payload.dropFirst(itemPrefix.count)))
    }

    public static func isPaletteCreation(_ payload: String) -> Bool {
        payload == spacer || payload == group || payload == widget
    }
}

/// Coordinates synchronous payload lookup for in-process Settings › Menu Bar chip drags.
@MainActor
public final class WellDragSession {
    public private(set) var activePayload: String?

    public init() {}

    public func begin(_ payload: String) {
        activePayload = payload
    }

    public func consume(hasInternalType: Bool) -> String? {
        guard hasInternalType, let payload = activePayload else { return nil }
        activePayload = nil
        return payload
    }

    public func clear() {
        activePayload = nil
    }
}

/// Caches decoded menu-bar item PNG images in memory so drag redraws and previews avoid repeated PNG decoding
/// (`SPEC-FURL-2026-11-17-002` R1).
@MainActor
public final class WellPictureImageCache {
    public static let shared = WellPictureImageCache()

    private let limit: Int
    private var images: [Data: NSImage] = [:]
    private var order: [Data] = []

    public var count: Int { images.count }

    public init(limit: Int = 64) {
        self.limit = max(1, limit)
    }

    public func image(for data: Data) -> NSImage? {
        guard !data.isEmpty else { return nil }
        if let cached = images[data] {
            if let idx = order.firstIndex(of: data) {
                order.remove(at: idx)
                order.append(data)
            }
            return cached
        }
        guard let decoded = NSImage(data: data) else { return nil }
        if order.count >= limit, let oldest = order.first {
            order.removeFirst()
            images.removeValue(forKey: oldest)
        }
        images[data] = decoded
        order.append(data)
        return decoded
    }
}

public enum ZoneWellTheme {
    public static func isDarkBackdrop(pictures: [ItemPicture], darkAppearance: Bool) -> Bool {
        let transparent = pictures.filter(\.hasTransparentBackground)
        guard !transparent.isEmpty else { return true }
        let darkGlyphCount = transparent.count { $0.glyphsAreLight == false }
        let lightGlyphCount = transparent.count { $0.glyphsAreLight == true }
        return darkGlyphCount <= lightGlyphCount
    }
}

/// The drop strips' colours as values, so their contrast can be checked (r3-c2-c3-app-display-accommodations-1): the
/// track from top to bottom, and its edge from top to bottom.
enum WellStripColors {
    static func track(dark: Bool, targeted: Bool) -> [StyleColor] {
        if dark {
            let alpha = targeted ? 1.0 : 0.95
            return [
                StyleColor(red: 0.153, green: 0.165, blue: 0.200, alpha: alpha),
                StyleColor(red: 0.118, green: 0.129, blue: 0.157, alpha: alpha),
            ]
        }
        return [
            StyleColor(red: 0.973, green: 0.980, blue: 0.988, alpha: targeted ? 0.99 : 0.96),
            StyleColor(red: 0.922, green: 0.933, blue: 0.961, alpha: targeted ? 0.98 : 0.94),
        ]
    }

    /// The edge, at 3:1 or more against the card where the track alone is too close to it (WCAG 1.4.11), and near
    /// opaque with Increase Contrast.
    static func edge(dark: Bool, increasedContrast: Bool) -> [StyleColor] {
        let ink = dark ? 1.0 : 0.0
        let alpha = increasedContrast ? (dark ? 0.85 : 0.8) : 0.5
        let edge = StyleColor(red: ink, green: ink, blue: ink, alpha: alpha)
        return [edge, edge]
    }

    /// The edge's width in points: 1.5 with Increase Contrast, 2 while a drag is over the strip.
    static func edgeWidth(targeted: Bool, increasedContrast: Bool) -> CGFloat {
        targeted ? 2 : increasedContrast ? 1.5 : 1
    }
}

/// The model of Settings › Menu Bar's zones (SPEC-FURL-2026-11-09-009 R1–R4): the chips of each zone from the last full
/// reading and the edits waiting, and what a drop does.
@Observable
public final class ZoneWellsModel {
    /// Set after a spacer dropped outside Always Hidden: the user ⌘-drags it into place (Q4).
    public private(set) var spacerToPlace = false
    @ObservationIgnored public let dragSession = WellDragSession()

    @ObservationIgnored let layout: LayoutController
    /// The profile in use, which the Visible card names with its lock (R7 of SPEC-FURL-2026-11-28-001).
    var activeProfile: Profile? { layout.profiles?.active }
    @ObservationIgnored let ownItems: OwnItemsController?
    @ObservationIgnored public var profiles: ProfilesController?
    @ObservationIgnored public var clickItem: ((BarMember, ClickButton) -> Void)?
    @ObservationIgnored public var runningApps: () -> Set<String> = { [] }
    @ObservationIgnored public var openSection: (SettingsSection) -> Void = { _ in }

    public init(layout: LayoutController, ownItems: OwnItemsController?) {
        self.layout = layout
        self.ownItems = ownItems
    }

    public func makeContextMenu(for chip: WellChip, in zone: Zone, chips: [WellChip]) -> NSMenu? {
        guard let key = chip.arrangementKey else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        addMoveMenuItems(for: key, to: menu, in: zone, chips: chips)

        switch chip.kind {
        case .item:
            menu.addItem(.separator())
            let canClick = canClickInMenuBar(for: key, in: zone)
            let leftItem = MenuAction.item(
                title: String(localized: "Click in Menu Bar", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.triggerClickInMenuBar(key, in: zone, button: .left)
            }
            leftItem.isEnabled = canClick
            menu.addItem(leftItem)

            let rightItem = MenuAction.item(
                title: String(localized: "Right-Click in Menu Bar", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.triggerClickInMenuBar(key, in: zone, button: .right)
            }
            rightItem.isEnabled = canClick
            menu.addItem(rightItem)

            menu.addItem(.separator())
            let kept = isKeptInFocusMode(key)
            let focusItem = MenuAction.item(
                title: String(localized: "Keep Visible in Focus Mode", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.toggleFocusAllowlist(key)
            }
            focusItem.state = kept ? .on : .off
            focusItem.isEnabled = canToggleFocusAllowlist
            menu.addItem(focusItem)

            let groupParent = NSMenuItem(
                title: String(localized: "Group", bundle: .module), action: nil, keyEquivalent: "")
            let groupSubmenu = NSMenu()
            groupSubmenu.autoenablesItems = false
            let currentGroup = ownItems?.items.group(containing: key)
            let canAssign = canAssignGroup
            let noneItem = MenuAction.item(
                title: String(localized: "None", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.assignGroup(nil, for: key)
            }
            noneItem.state = currentGroup == nil ? .on : .off
            noneItem.isEnabled = canAssign && currentGroup != nil
            groupSubmenu.addItem(noneItem)

            if let groups = ownItems?.items.groups, !groups.isEmpty {
                groupSubmenu.addItem(.separator())
                for group in groups {
                    let groupTitle = group.name.isEmpty ? String(localized: "Group", bundle: .module) : group.name
                    let entry = MenuAction.item(title: groupTitle, keyEquivalent: "") { [weak self] in
                        self?.assignGroup(group.id, for: key)
                    }
                    entry.state = currentGroup?.id == group.id ? .on : .off
                    entry.isEnabled = canAssign
                    groupSubmenu.addItem(entry)
                }
            }
            groupParent.submenu = groupSubmenu
            menu.addItem(groupParent)

            menu.addItem(.separator())
            menu.addItem(
                MenuAction.item(title: String(localized: "Shortcut…", bundle: .module), keyEquivalent: "") {
                    [weak self] in self?.openSection(.shortcuts)
                })

        case .spacer(let id):
            menu.addItem(.separator())
            let currentStyle = ownItems?.items.spacers.first(where: { $0.id == id })?.style ?? chip.spacerStyle
            let canEdit = ownItems != nil && layout.editBlock == nil
            for style in SpacerStyle.allCases {
                let styleItem = MenuAction.item(title: style.menuTitle, keyEquivalent: "") { [weak self] in
                    self?.setSpacerStyle(style, id: id)
                }
                styleItem.state = currentStyle == style ? .on : .off
                styleItem.isEnabled = canEdit
                menu.addItem(styleItem)
            }
            menu.addItem(.separator())
            let deleteItem = MenuAction.item(
                title: String(localized: "Delete", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.deleteSpacer(id)
            }
            deleteItem.isEnabled = canEdit
            menu.addItem(deleteItem)

        case .group(let id):
            menu.addItem(.separator())
            menu.addItem(
                MenuAction.item(title: String(localized: "Configure Group…", bundle: .module), keyEquivalent: "") {
                    [weak self] in self?.openSection(.secondaryBar)
                })
            menu.addItem(.separator())
            let deleteItem = MenuAction.item(
                title: String(localized: "Delete", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.deleteGroup(id)
            }
            deleteItem.isEnabled = canDeleteGroup(id)
            menu.addItem(deleteItem)

        case .widget(let id):
            menu.addItem(.separator())
            let runItem = MenuAction.item(
                title: String(localized: "Run Widget", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.runWidget(id)
            }
            runItem.isEnabled = ownItems != nil
            menu.addItem(runItem)

            let enabled = ownItems?.items.widgets.first(where: { $0.id == id })?.isEnabled ?? true
            let toggleItem = MenuAction.item(
                title: String(localized: "Enabled", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.toggleWidgetEnabled(id)
            }
            toggleItem.state = enabled ? .on : .off
            toggleItem.isEnabled = ownItems != nil && layout.editBlock == nil
            menu.addItem(toggleItem)

            menu.addItem(
                MenuAction.item(title: String(localized: "Configure Widgets…", bundle: .module), keyEquivalent: "") {
                    [weak self] in self?.openSection(.widgets)
                })
            menu.addItem(.separator())
            let deleteItem = MenuAction.item(
                title: String(localized: "Delete", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.deleteWidget(id)
            }
            deleteItem.isEnabled = ownItems != nil && layout.editBlock == nil
            menu.addItem(deleteItem)

        case .locked, .system, .newItems:
            return nil
        }
        return menu
    }

    private func addMoveMenuItems(for key: ItemKey, to menu: NSMenu, in zone: Zone, chips: [WellChip]) {
        let items = chips.compactMap(\.arrangementKey)
        let index = items.firstIndex(of: key)
        let left = MenuAction.item(title: String(localized: "Move Left", bundle: .module), keyEquivalent: "") {
            [weak self] in self?.moveLeft(key)
        }
        left.isEnabled = acceptsItems && (index.map { $0 > 0 } ?? false)
        menu.addItem(left)

        let right = MenuAction.item(title: String(localized: "Move Right", bundle: .module), keyEquivalent: "") {
            [weak self] in self?.moveRight(key)
        }
        right.isEnabled = acceptsItems && (index.map { $0 < items.count - 1 } ?? false)
        menu.addItem(right)

        menu.addItem(.separator())
        for other in Zone.wellOrder where other != zone {
            let moveItem = MenuAction.item(
                title: String(localized: "Move to \(other.title)", bundle: .module), keyEquivalent: ""
            ) { [weak self] in
                self?.move(key, to: other)
            }
            moveItem.isEnabled = acceptsItems
            menu.addItem(moveItem)
        }
    }

    public func barMember(for key: ItemKey, fallbackZone: Zone) -> BarMember? {
        guard !key.isOwnItem, let reading = layout.lastFullReading else { return nil }
        if let (index, actualZone) = BarMembers.placed(in: reading).first(where: {
            reading.identities[$0.index].stableKey == key
        }) {
            return BarMember(
                key: key, appName: reading.items[index].appName, zone: actualZone,
                width: reading.items[index].reading.frame.width, itemName: key.name)
        }
        guard let index = reading.identities.firstIndex(of: .stable(key)) else { return nil }
        return BarMember(
            key: key, appName: reading.items[index].appName, zone: fallbackZone,
            width: reading.items[index].reading.frame.width, itemName: key.name)
    }

    public func canClickInMenuBar(for key: ItemKey, in zone: Zone) -> Bool {
        layout.canDrag && !layout.recordsDrags && clickItem != nil && barMember(for: key, fallbackZone: zone) != nil
    }

    public func triggerClickInMenuBar(_ key: ItemKey, in zone: Zone, button: ClickButton) {
        guard canClickInMenuBar(for: key, in: zone), let member = barMember(for: key, fallbackZone: zone) else {
            return
        }
        clickItem?(member, button)
    }

    public var canToggleFocusAllowlist: Bool {
        layout.profiles?.active != nil && !layout.activeIsLocked
    }

    public func isKeptInFocusMode(_ key: ItemKey) -> Bool {
        layout.profiles?.active?.focusAllowlist.contains(key) == true
    }

    public func toggleFocusAllowlist(_ key: ItemKey) {
        guard canToggleFocusAllowlist else { return }
        let next = !isKeptInFocusMode(key)
        if let profiles {
            profiles.setKept(key, next)
        } else if let active = layout.profiles?.active {
            layout.updateProfiles { set in
                set = set.updating(active.id) { profile in
                    var list = profile.focusAllowlist.filter { $0 != key }
                    if next, list.count < ProfileRules.mostKeys {
                        list.append(key)
                    }
                    profile.focusAllowlist = list
                }
            }
        }
    }

    public var canAssignGroup: Bool {
        acceptsItems && !layout.recordsDrags && ownItems != nil
    }

    private func effectiveRunningApps() -> Set<String> {
        let provided = runningApps()
        if !provided.isEmpty { return provided }
        guard let reading = layout.lastFullReading else { return [] }
        return Set(reading.scan.apps.filter { $0.outcome == .read }.compactMap(\.target.bundleIdentifier))
    }

    public func assignGroup(_ groupID: UUID?, for key: ItemKey) {
        guard canAssignGroup, let ownItems else { return }
        let current = ownItems.items.group(containing: key)
        if current?.id == groupID { return }
        if current != nil {
            _ = ownItems.removeMember(key)
        }
        if let groupID {
            _ = ownItems.addMember(
                key, toGroup: groupID, reading: layout.lastFullReading, running: effectiveRunningApps())
        }
    }

    public func setSpacerStyle(_ style: SpacerStyle, id: UUID) {
        guard layout.editBlock == nil else { return }
        ownItems?.setStyle(style, ofSpacer: id)
    }

    public func deleteSpacer(_ id: UUID) {
        guard layout.editBlock == nil else { return }
        ownItems?.removeSpacer(id)
    }

    public func canDeleteGroup(_ id: UUID) -> Bool {
        guard let ownItems, layout.editBlock == nil else { return false }
        let hasMembers = !(ownItems.items.groups.first(where: { $0.id == id })?.members.isEmpty ?? true)
        return !hasMembers || (layout.canDrag && !layout.recordsDrags)
    }

    public func deleteGroup(_ id: UUID) {
        guard canDeleteGroup(id) else { return }
        _ = ownItems?.removeGroup(id)
    }

    public func runWidget(_ id: UUID) {
        ownItems?.runWidget(id)
    }

    public func toggleWidgetEnabled(_ id: UUID) {
        guard layout.editBlock == nil, let current = ownItems?.items.widgets.first(where: { $0.id == id }) else {
            return
        }
        ownItems?.setWidgetEnabled(!current.isEnabled, id: id)
    }

    public func deleteWidget(_ id: UUID) {
        guard layout.editBlock == nil else { return }
        ownItems?.removeWidget(id)
    }

    /// Whether a payload may be dropped into the wells (items require `acceptsItems`; New items and Spacer stay active).
    public func acceptsPayload(_ payload: String) -> Bool {
        if payload == WellPayload.newItems || payload == WellPayload.spacer {
            return true
        }
        if payload == WellPayload.group || payload == WellPayload.widget {
            return acceptsItems && ownItems != nil
        }
        guard WellPayload.key(of: payload) != nil else { return false }
        return acceptsItems
    }

    /// Static notices preventing item moves right above the three strips (excluding `.unsettled`).
    public var staticUnavailableNotice: LayoutController.Notice? {
        guard !acceptsItems else { return nil }
        if layout.recordsDrags { return .recordsDrags }
        if !layout.accessibilityAllowed { return .needsAccessibility }
        if !layout.canDrag { return .cannotPost }
        if let block = layout.editBlock {
            switch block {
            case .locked:
                return .locked(layout.profiles?.active?.name ?? "")
            case .modeOn:
                if let mode = layout.mode { return .mode(mode) }
            default:
                break
            }
        }
        if case .running = layout.activity { return nil }
        if !layout.zonesCanArrange { return .zonesProblem }
        return nil
    }

    /// Transient progress notice rendered below the three strips while arranging or switching profiles, even when a
    /// static notice (e.g. locked profile or active mode) sits above the strips (PROF-06, PROF-07).
    public var transientNotice: LayoutController.Notice? {
        guard !acceptsItems else { return nil }
        if case .running(let kind, let moved, let total) = layout.activity {
            if kind == .profile, total > 0,
                let name = layout.requestedProfile.flatMap({ layout.profiles?.profile($0)?.name })
            {
                return .switching(to: name, moved: moved, of: total)
            }
            return .running(kind, moved: moved, of: total)
        }
        return nil
    }

    /// Why items cannot be moved now, or `nil` when `acceptsItems` is `true` (ignoring `.unsettled`).
    public var unavailableNotice: LayoutController.Notice? {
        staticUnavailableNotice ?? transientNotice
    }

    /// Stops an active arrangement or profile switch from the inline progress bar.
    public func cancelArrangement() {
        layout.cancel()
    }

    public var showsRepairAction: Bool {
        guard layout.zonesOutOfOrder, layout.canDrag, layout.editBlock == nil else { return false }
        if case .running = layout.activity { return false }
        return true
    }

    public func repairControls() {
        layout.repairControls()
    }

    /// Whether item chips may be dropped now: NookBar may drag (and either zones are ready or auto-repairable
    /// out-of-order controls), is not moving items (R3), and the profile in use is neither locked nor in a mode.
    public var acceptsItems: Bool {
        guard layout.canDrag, layout.editBlock == nil, (layout.zonesCanArrange || layout.zonesOutOfOrder) else {
            return false
        }
        if case .running = layout.activity { return false }
        return true
    }

    /// The identifier every spacer of the user's starts with.
    static let spacerPrefix = ItemIdentity.ownIdentifierPrefix + OwnItemKind.spacer.rawValue + "."

    /// The chips of `zone`, left to right: in `Visible`, movable items + own items followed by `New items` right before
    /// macOS's trailing locked items; in `Hidden` and `Always Hidden`, `New items` stays first (`R1`, `R3`, `R4`).
    public func chips(in zone: Zone) -> [WellChip] {
        let itemWidths: [ItemKey: Double] = {
            guard let reading = layout.lastFullReading else { return [:] }
            var widths: [ItemKey: Double] = [:]
            for (index, identity) in reading.identities.enumerated() {
                if let key = identity.arrangementKey {
                    widths[key] = reading.items[index].reading.frame.width
                }
            }
            return widths
        }()
        let rows = layout.rows(in: zone)
        let itemChips: [WellChip] = rows.compactMap { row in
            if let (ownKind, id) = row.key.ownItem {
                switch ownKind {
                case .spacer:
                    if let ownItems {
                        guard let spacer = ownItems.items.spacers.first(where: { $0.id == id }) else { return nil }
                        return WellChip(
                            kind: .spacer(id), appName: "NookBar", width: spacer.width, spacerStyle: spacer.style)
                    }
                    return WellChip(
                        kind: .spacer(id), appName: "NookBar", width: itemWidths[row.key] ?? SpacerWidth.standard)
                case .group:
                    if let ownItems {
                        guard let group = ownItems.items.groups.first(where: { $0.id == id }) else { return nil }
                        let title = group.name.isEmpty ? String(localized: "Group", bundle: .module) : group.name
                        return WellChip(
                            kind: .group(id), appName: "NookBar", itemName: title, width: itemWidths[row.key],
                            symbol: group.symbol)
                    }
                    return WellChip(
                        kind: .group(id), appName: "NookBar", itemName: row.itemName, width: itemWidths[row.key],
                        symbol: ItemGroup.standardSymbol)
                case .widget:
                    if let ownItems {
                        guard let widget = ownItems.items.widgets.first(where: { $0.id == id }), widget.isEnabled else {
                            return nil
                        }
                        let label = widget.badge.isEmpty ? widget.action.effective.title : widget.badge
                        return WellChip(
                            kind: .widget(id), appName: "NookBar", itemName: label, width: itemWidths[row.key],
                            symbol: widget.drawnSymbol)
                    }
                    return WellChip(
                        kind: .widget(id), appName: "NookBar", itemName: row.itemName, width: itemWidths[row.key],
                        symbol: "star")
                }
            }
            return WellChip(
                kind: .item(row.key), appName: row.appName, itemName: row.itemName,
                bundleIdentifier: row.key.bundleIdentifier, width: itemWidths[row.key])
        }
        var bodyChips: [WellChip] = []
        if let reading = layout.lastFullReading,
            let alwaysHidden = reading.identities.firstIndex(of: .own(ControlItem.alwaysHiddenDivider.identifier)),
            let hidden = reading.identities.firstIndex(of: .own(ControlItem.hiddenDivider.identifier)),
            alwaysHidden < hidden
        {
            let identities = reading.identities
            func zoneAt(_ index: Int) -> Zone {
                index < alwaysHidden ? .alwaysHidden : index < hidden ? .hidden : .visible
            }
            let presentKeys = Set(itemChips.compactMap(\.arrangementKey))
            var beforeKey: [ItemKey: [WellChip]] = [:]
            var pendingNonItems: [WellChip] = []
            for (index, identity) in identities.enumerated() where zoneAt(index) == zone {
                switch identity {
                case .system(let position):
                    pendingNonItems.append(
                        WellChip(
                            kind: .system(position), appName: reading.items[index].appName,
                            width: reading.items[index].reading.frame.width))
                default:
                    if let key = identity.arrangementKey, presentKeys.contains(key) {
                        if !pendingNonItems.isEmpty {
                            beforeKey[key, default: []] += pendingNonItems
                            pendingNonItems.removeAll()
                        }
                    } else if let key = identity.stableKey, LockedItems.isLocked(identity) {
                        pendingNonItems.append(
                            WellChip(
                                kind: .locked(key), appName: reading.items[index].appName, itemName: key.name,
                                bundleIdentifier: key.bundleIdentifier,
                                width: reading.items[index].reading.frame.width))
                    }
                }
            }
            for chip in itemChips {
                if let key = chip.arrangementKey, let leading = beforeKey[key] {
                    bodyChips += leading
                }
                bodyChips.append(chip)
            }
            bodyChips += pendingNonItems
        } else {
            bodyChips = itemChips
        }

        if layout.newItemZone == zone {
            let newChip = WellChip(kind: .newItems, appName: "")
            if zone == .visible {
                let insertAt = Self.trailingLockedStart(in: bodyChips) ?? bodyChips.count
                bodyChips.insert(newChip, at: insertAt)
            } else {
                bodyChips.insert(newChip, at: 0)
            }
        }
        return bodyChips
    }

    /// Start index of the trailing contiguous `.system` / `.locked` region in `zone`, or `nil` when absent.
    public func trailingLockedStart(in zone: Zone) -> Int? {
        Self.trailingLockedStart(in: chips(in: zone))
    }

    private static func trailingLockedStart(in chips: [WellChip]) -> Int? {
        var index = chips.count
        while index > 0, chips[index - 1].isImmovableSystemItem {
            index -= 1
        }
        return index < chips.count ? index : nil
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

    /// A drop of `payload` in `zone`, in front of the chip at `index` of that zone, or after the last one (R1, R2, R4).
    @discardableResult
    public func drop(_ payload: String, in zone: Zone, before index: Int?) -> Bool {
        let zoneChips = chips(in: zone)
        let lockedStart = Self.trailingLockedStart(in: zoneChips)
        if let lockedStart, let index, index > lockedStart {
            return false
        }
        if payload == WellPayload.newItems {
            layout.newItemZone = zone
            return true
        }
        if WellPayload.isPaletteCreation(payload) {
            guard let ownItems else { return false }
            if !acceptsItems || layout.editorArrangement == nil {
                guard payload == WellPayload.spacer else { return false }
                _ = ownItems.addSpacer()
                spacerToPlace = zone != .alwaysHidden
                return true
            }
            let createdKey: ItemKey
            switch payload {
            case WellPayload.spacer:
                createdKey = ItemKey.ownItem(.spacer, id: ownItems.addSpacer(showingZones: false))
            case WellPayload.group:
                createdKey = ItemKey.ownItem(
                    .group,
                    id: ownItems.addGroup(
                        name: String(localized: "Group", bundle: .module), showingZones: false))
            case WellPayload.widget:
                createdKey = ItemKey.ownItem(
                    .widget,
                    id: ownItems.addWidget(symbol: "star", badge: "", action: .secondaryBar, showingZones: false))
            default:
                return false
            }
            spacerToPlace = false
            return placeKey(createdKey, in: zone, before: index, zoneChips: zoneChips, lockedStart: lockedStart)
        }
        guard acceptsItems, let key = WellPayload.key(of: payload) else {
            return false
        }
        return placeKey(key, in: zone, before: index, zoneChips: zoneChips, lockedStart: lockedStart)
    }

    private func placeKey(
        _ key: ItemKey, in zone: Zone, before index: Int?, zoneChips: [WellChip], lockedStart: Int?
    ) -> Bool {
        guard let arrangement = layout.editorArrangement else { return false }
        let keys = arrangement.keys(in: zone)
        // Chips without an arrangementKey (`New items`) do not count as places among movable items; `before: nil` targets end of movable items.
        let effectiveIndex = index ?? lockedStart
        let itemIndex = effectiveIndex.map { chipIndex in
            zoneChips.prefix(chipIndex).count { $0.arrangementKey != nil }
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

extension SpacerStyle {
    var menuTitle: String {
        switch self {
        case .blank: String(localized: "Blank", bundle: .module)
        case .line: String(localized: "Line", bundle: .module)
        case .dot: String(localized: "Dot", bundle: .module)
        }
    }
}

public enum WellChipLayout {
    public static let trackContentHeight = 26.0
    public static let minimumChipWidth = 18.0
    public static let maximumChipWidth = 220.0
    public static let fallbackSquare = 22.0

    public static func size(
        for picture: ItemPicture?, chipWidth: Double? = nil, trackContentHeight: Double = Self.trackContentHeight
    ) -> CGSize {
        guard let picture, picture.pixelHeight > 0 else {
            let side = min(fallbackSquare, trackContentHeight)
            return CGSize(width: side, height: side)
        }
        if let scale = picture.pointScale, scale > 0, picture.pixelWidth > 1, picture.pixelHeight > 1 {
            let nativeHeight = Double(picture.pixelHeight) / scale
            if nativeHeight <= trackContentHeight {
                let nativeWidth = Double(picture.pixelWidth) / scale
                let width = min(max(nativeWidth, minimumChipWidth), maximumChipWidth)
                return CGSize(width: width, height: nativeHeight)
            }
        }
        let aspectWidth = Double(picture.pixelWidth) / Double(picture.pixelHeight) * trackContentHeight
        let useAspect = picture.pixelWidth > 1 && picture.pixelHeight > 1
        let raw = useAspect ? aspectWidth : (picture.pointWidth ?? chipWidth ?? aspectWidth)
        let candidate = (raw.isFinite && raw > 0) ? raw : aspectWidth
        let width = min(max(candidate.rounded(.toNearestOrAwayFromZero), minimumChipWidth), maximumChipWidth)
        return CGSize(width: width, height: trackContentHeight)
    }

    public static func dragPreviewSize(for imageSize: CGSize, pointScale: Double? = nil) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGSize(width: fallbackSquare, height: trackContentHeight)
        }
        if let scale = pointScale, scale > 0 {
            let nativeHeight = imageSize.height / scale
            if nativeHeight <= trackContentHeight {
                let nativeWidth = imageSize.width / scale
                let width = min(max(nativeWidth, minimumChipWidth), maximumChipWidth)
                return CGSize(width: width, height: nativeHeight)
            }
        }
        let scaled = (imageSize.width / imageSize.height * trackContentHeight).rounded(.toNearestOrAwayFromZero)
        let width = min(max(scaled, minimumChipWidth), maximumChipWidth)
        return CGSize(width: width, height: trackContentHeight)
    }
}

public struct WellChipSlot: Equatable, Sendable {
    public var index: Int
    public var frame: ScreenRect

    public init(index: Int, frame: ScreenRect) {
        self.index = index
        self.frame = frame
    }
}

public struct WellInsertion: Equatable, Sendable {
    public var beforeIndex: Int?
    public var caretX: Double
    public var caretMinY: Double
    public var caretHeight: Double

    public init(beforeIndex: Int?, caretX: Double, caretMinY: Double, caretHeight: Double) {
        self.beforeIndex = beforeIndex
        self.caretX = caretX
        self.caretMinY = caretMinY
        self.caretHeight = caretHeight
    }
}

public enum WellDropTarget {
    public static func isOverLockedTail(at point: ScreenPoint, in slots: [WellChipSlot], lockedFrom: Int?) -> Bool {
        guard let lockedMinX = lockedTailMinX(in: slots, lockedFrom: lockedFrom) else { return false }
        return point.x >= lockedMinX
    }

    public static func insertion(
        at point: ScreenPoint, in slots: [WellChipSlot], lockedFrom: Int? = nil
    ) -> WellInsertion? {
        guard !slots.isEmpty else { return nil }
        let ordered = slots.sorted { $0.index < $1.index }
        if let lockedFrom {
            let lockedSlots = ordered.filter { $0.index >= lockedFrom }
            let movableSlots = ordered.filter { $0.index < lockedFrom }
            if let lockedMinX = lockedSlots.map(\.frame.minX).min(), point.x >= lockedMinX {
                return nil
            }
            if movableSlots.isEmpty {
                guard let firstLocked = lockedSlots.min(by: { $0.frame.minX < $1.frame.minX }) else { return nil }
                return WellInsertion(
                    beforeIndex: lockedFrom, caretX: firstLocked.frame.minX - 4,
                    caretMinY: firstLocked.frame.minY, caretHeight: max(firstLocked.frame.height, 24))
            }
            return resolveInsertion(at: point, in: movableSlots, endBeforeIndex: lockedFrom)
        }
        return resolveInsertion(at: point, in: ordered, endBeforeIndex: nil)
    }

    private static func lockedTailMinX(in slots: [WellChipSlot], lockedFrom: Int?) -> Double? {
        guard let lockedFrom else { return nil }
        return slots.filter { $0.index >= lockedFrom }.map(\.frame.minX).min()
    }

    private static func resolveInsertion(
        at point: ScreenPoint, in ordered: [WellChipSlot], endBeforeIndex: Int?
    ) -> WellInsertion? {
        guard !ordered.isEmpty else { return nil }
        let maxIndex = ordered.last?.index ?? 0
        var rows: [[WellChipSlot]] = []
        for slot in ordered.sorted(by: {
            if abs($0.frame.midY - $1.frame.midY) <= min($0.frame.height, $1.frame.height) * 0.5 {
                return $0.frame.minX < $1.frame.minX
            }
            return $0.frame.midY < $1.frame.midY
        }) {
            if var lastRow = rows.last, let anchor = lastRow.first,
                abs(slot.frame.midY - anchor.frame.midY) <= min(slot.frame.height, anchor.frame.height) * 0.5
            {
                lastRow.append(slot)
                lastRow.sort { $0.frame.minX < $1.frame.minX }
                rows[rows.count - 1] = lastRow
            } else {
                rows.append([slot])
            }
        }
        guard
            let row = rows.min(by: { lhs, rhs in
                rowDistance(point.y, to: lhs) < rowDistance(point.y, to: rhs)
            }),
            let lastInRow = row.last
        else { return nil }
        let rowMinY = row.map(\.frame.minY).min() ?? lastInRow.frame.minY
        let rowMaxY = row.map(\.frame.maxY).max() ?? lastInRow.frame.maxY
        let rowHeight = max(rowMaxY - rowMinY, 24)

        for (pos, slot) in row.enumerated() where point.x < slot.frame.midX {
            let caretX = pos > 0 ? (row[pos - 1].frame.maxX + slot.frame.minX) / 2 : slot.frame.minX - 2
            return WellInsertion(
                beforeIndex: slot.index, caretX: caretX, caretMinY: rowMinY, caretHeight: rowHeight)
        }
        let nextIndex = lastInRow.index < maxIndex ? lastInRow.index + 1 : endBeforeIndex
        return WellInsertion(
            beforeIndex: nextIndex, caretX: lastInRow.frame.maxX + 2, caretMinY: rowMinY, caretHeight: rowHeight)
    }

    private static func rowDistance(_ y: Double, to row: [WellChipSlot]) -> Double {
        let minY = row.map(\.frame.minY).min() ?? 0
        let maxY = row.map(\.frame.maxY).max() ?? 0
        if y < minY { return minY - y }
        if y > maxY { return y - maxY }
        return 0
    }
}
