import AppKit
import Foundation
import NookBarCore
import Observation

/// One of the user's status items of NookBar's, as `OwnItemsController` sees it (R5, R6, R10): tests stand in a fake;
/// the app wraps `NSStatusItem` in `OwnStatusBarItem`.
@MainActor
public protocol OwnStatusItemHosting: AnyObject {
    /// Draws the item: a fixed `length` for a spacer (nil for one that fits its content), an SF Symbol, a title, and the
    /// label VoiceOver reads.
    func show(length: Double?, symbol: String?, title: String, label: String)
    var onClick: (() -> Void)? { get set }
    /// Where the item is, for the secondary bar it opens; nil before AppKit has placed it.
    var anchor: BarAnchor? { get }
    /// Takes the item out of the menu bar; `clearingPosition` sets its autosave name to nil first, so that macOS forgets
    /// its place (BAR-16).
    func remove(clearingPosition: Bool)
}

/// What a group needs of the arrangement (R6): leave to drag, and the move of slice 5.
@MainActor
public protocol ItemMoving: AnyObject {
    /// Accessibility granted and macOS's leave to post events.
    var canDrag: Bool { get }
    var accessibilityAllowed: Bool { get }
    /// A Debug or measure copy that records its events.
    var recordsDrags: Bool { get }
    /// `locked` or `modeOn` while Settings may not arrange the profile in use (R5, R6 of slice 8), else nil.
    var editBlock: ArrangeReason? { get }
    /// Queues a move of `key` to the front of `zone`, as Settings › Menu Bar's arrangement does.
    func move(_ key: ItemKey, to zone: Zone)
}

/// An item the user may add to a group (R6): another app's item with a stable key, not locked, in no group, of an app
/// that runs, in the zone the last full reading found it in.
public struct GroupCandidate: Equatable, Identifiable, Sendable {
    public var key: ItemKey
    public var appName: String
    public var zone: Zone

    public var id: ItemKey { key }

    public init(key: ItemKey, appName: String, zone: Zone) {
        self.key = key
        self.appName = appName
        self.zone = zone
    }
}

/// The user's spacers, groups and widgets (BAR-05, BAR-06, BAR-07, BAR-11, BAR-16, R5, R6, R10): it makes their status
/// items from `layout.json` after NookBar's own five, keeps the file, titles each group's button with its present members,
/// moves members in and out of Hidden through the arrangement, and removes every item when NookBar quits.
@Observable
public final class OwnItemsController {
    /// Why a member was not added (R6).
    public enum Refusal: String, Sendable {
        case noAccessibility = "no-accessibility"
        case cannotPost = "cannot-post"
        case recording
        case notMovable = "not-movable"
        case inAnotherGroup = "in-another-group"
        /// An item on the bar is known only by its place, so the arrangement cannot plan a move (HIDE-32).
        case cannotPlan = "cannot-plan"
        /// The profile in use is locked (R5 of slice 8).
        case locked
        /// Focus Mode or Clean Setup is on (R6 of slice 8).
        case modeOn = "mode-on"
    }

    /// The symbol of a group's button.
    public static let groupSymbol = "square.stack"

    public private(set) var items: OwnItems
    /// Why the last member could not be added, until the next try.
    public private(set) var refusal: Refusal?

    @ObservationIgnored public var onGroupClick: ((UUID, BarAnchor?) -> Void)?
    @ObservationIgnored public var onWidgetClick: ((WidgetAction, BarAnchor?) -> Void)?
    @ObservationIgnored public var onEvent: ((BarEvent) -> Void)?

    @ObservationIgnored private let store: any OwnItemsStoring
    @ObservationIgnored private let makeItem: (OwnItemKind, UUID) -> any OwnStatusItemHosting
    @ObservationIgnored private let mover: any ItemMoving
    @ObservationIgnored private let showEveryZone: () -> Void
    @ObservationIgnored private var hosts: [UUID: any OwnStatusItemHosting] = [:]
    @ObservationIgnored private var titles: [UUID: String] = [:]

    public init(
        store: any OwnItemsStoring,
        makeItem: @escaping (OwnItemKind, UUID) -> any OwnStatusItemHosting,
        mover: any ItemMoving,
        showEveryZone: @escaping () -> Void
    ) {
        self.store = store
        self.makeItem = makeItem
        self.mover = mover
        self.showEveryZone = showEveryZone
        items = store.items
    }

    /// Makes the status items of `layout.json`, after NookBar's own five.
    public func start() {
        for spacer in items.spacers {
            draw(spacer)
        }
        for group in items.groups {
            draw(group)
        }
        for widget in items.widgets {
            draw(widget)
        }
        onEvent?(
            .madeOwnItems(spacers: items.spacers.count, groups: items.groups.count, widgets: items.widgets.count))
    }

    @discardableResult
    public func addSpacer(width: Double = SpacerWidth.standard) -> UUID {
        let spacer = Spacer(width: width)
        items.spacers.append(spacer)
        save()
        draw(spacer)
        // macOS puts a new item at the left end, maybe in a collapsed zone: every zone shows, so that the user can
        // ⌘-drag it in place (R5, Q9).
        showEveryZone()
        return spacer.id
    }

    public func setWidth(_ width: Double, ofSpacer id: UUID) {
        guard let index = items.spacers.firstIndex(where: { $0.id == id }) else { return }
        items.spacers[index].width = SpacerWidth.nearest(width)
        save()
        draw(items.spacers[index])
    }

    public func removeSpacer(_ id: UUID) {
        guard items.spacers.contains(where: { $0.id == id }) else { return }
        items.spacers.removeAll { $0.id == id }
        save()
        removeHost(id)
    }

    @discardableResult
    public func addGroup(name: String) -> UUID {
        let group = ItemGroup(name: name)
        items.groups.append(group)
        save()
        draw(group)
        showEveryZone()
        return group.id
    }

    public func rename(group id: UUID, to name: String) {
        guard let index = items.groups.firstIndex(where: { $0.id == id }) else { return }
        let group = items.groups[index]
        items.groups[index] = ItemGroup(id: id, name: name, members: group.members, otherFields: group.otherFields)
        save()
        draw(items.groups[index])
    }

    /// Removes a group; its members go back to their zones. Refused while the profile in use is held (R5, R6 of slice 8).
    @discardableResult
    public func removeGroup(_ id: UUID) -> Refusal? {
        if let held = heldRefusal() {
            return refuse(held)
        }
        guard let group = items.groups.first(where: { $0.id == id }) else { return nil }
        items.groups.removeAll { $0.id == id }
        save()
        for member in group.members {
            mover.move(member.key, to: member.previousZone)
        }
        removeHost(id)
        titles[id] = nil
        return nil
    }

    /// The items the user may add to a group now (R6.e).
    public func candidates(in reading: MenuBarReading?, running: Set<String>) -> [GroupCandidate] {
        guard let reading else { return [] }
        return BarMembers.placed(in: reading).compactMap { index, zone in
            let identity = reading.identities[index]
            guard let key = identity.stableKey, !LockedItems.isLocked(identity), running.contains(key.bundleIdentifier),
                items.group(containing: key) == nil
            else { return nil }
            return GroupCandidate(key: key, appName: reading.items[index].appName, zone: zone)
        }
    }

    /// Adds `key` to group `id` and moves it to Hidden, or says why not (R6).
    @discardableResult
    public func addMember(_ key: ItemKey, toGroup id: UUID, reading: MenuBarReading?, running: Set<String>) -> Refusal?
    {
        let refusal = memberRefusal(key, reading: reading, running: running)
        self.refusal = refusal
        if let refusal {
            onEvent?(.memberRefused(refusal))
            return refusal
        }
        guard let index = items.groups.firstIndex(where: { $0.id == id }),
            let candidate = candidates(in: reading, running: running).first(where: { $0.key == key })
        else { return nil }
        items.groups[index].members.append(GroupMember(key: key, previousZone: candidate.zone))
        save()
        mover.move(key, to: .hidden)
        retitle()
        return nil
    }

    /// Why the profile in use takes no move from a group now (R5, R6 of slice 8), or nil.
    private func heldRefusal() -> Refusal? {
        switch mover.editBlock {
        case .locked: .locked
        case .some: .modeOn
        case nil: nil
        }
    }

    private func refuse(_ refusal: Refusal) -> Refusal {
        self.refusal = refusal
        onEvent?(.memberRefused(refusal))
        return refusal
    }

    private func memberRefusal(_ key: ItemKey, reading: MenuBarReading?, running: Set<String>) -> Refusal? {
        if let held = heldRefusal() { return held }
        if !mover.accessibilityAllowed { return .noAccessibility }
        if mover.recordsDrags { return .recording }
        if !mover.canDrag { return .cannotPost }
        if items.group(containing: key) != nil { return .inAnotherGroup }
        guard candidates(in: reading, running: running).contains(where: { $0.key == key }) else { return .notMovable }
        // Slice 5's move refuses a bar with an item known only by its place; the member would be saved but never move.
        guard let reading, case .success = ArrangementPlanner.read(reading.identities, zonesShown: reading.zonesShown)
        else { return .cannotPlan }
        return nil
    }

    /// Takes `key` out of its group and moves it back to the zone it came from (R6.c); refused while the profile in use
    /// is held (R5, R6 of slice 8).
    @discardableResult
    public func removeMember(_ key: ItemKey) -> Refusal? {
        if let held = heldRefusal() {
            return refuse(held)
        }
        guard let index = items.groups.firstIndex(where: { $0.members.contains { $0.key == key } }),
            let member = items.groups[index].members.first(where: { $0.key == key })
        else { return nil }
        items.groups[index].members.removeAll { $0.key == key }
        save()
        mover.move(key, to: member.previousZone)
        retitle()
        return nil
    }

    @discardableResult
    public func addWidget(symbol: String, badge: String, action: WidgetAction) -> UUID {
        let widget = Widget(symbol: symbol, badge: badge, action: action)
        items.widgets.append(widget)
        save()
        draw(widget)
        showEveryZone()
        return widget.id
    }

    public func updateWidget(_ widget: Widget) {
        guard let index = items.widgets.firstIndex(where: { $0.id == widget.id }) else { return }
        items.widgets[index] = Widget(
            id: widget.id, symbol: widget.symbol, badge: widget.badge, action: widget.action,
            otherFields: widget.otherFields)
        save()
        draw(items.widgets[index])
    }

    public func removeWidget(_ id: UUID) {
        guard items.widgets.contains(where: { $0.id == id }) else { return }
        items.widgets.removeAll { $0.id == id }
        save()
        removeHost(id)
    }

    /// Titles each group's button with its members present in `reading` whose app runs (R6.d).
    public func refreshTitles(reading: MenuBarReading?, running: Set<String>) {
        lastReading = reading
        lastRunning = running
        retitle()
    }

    /// Quitting: every item leaves the menu bar, keeping its autosave name (R5.c).
    public func removeAll() {
        let count = hosts.count
        for host in hosts.values {
            host.remove(clearingPosition: false)
        }
        hosts = [:]
        onEvent?(.removedOwnItems(count))
    }

    // MARK: - Drawing

    @ObservationIgnored private var lastReading: MenuBarReading?
    @ObservationIgnored private var lastRunning: Set<String> = []

    private func save() {
        store.save(items)
    }

    private func host(_ kind: OwnItemKind, _ id: UUID) -> any OwnStatusItemHosting {
        if let host = hosts[id] {
            return host
        }
        let host = makeItem(kind, id)
        host.onClick = { [weak self] in self?.clicked(kind, id) }
        hosts[id] = host
        return host
    }

    private func removeHost(_ id: UUID) {
        hosts[id]?.remove(clearingPosition: true)
        hosts[id] = nil
    }

    private func draw(_ spacer: Spacer) {
        host(.spacer, spacer.id).show(
            length: spacer.width, symbol: nil, title: "", label: String(localized: "Spacer", bundle: .module))
    }

    private func draw(_ group: ItemGroup) {
        host(.group, group.id).show(
            length: nil, symbol: Self.groupSymbol, title: titles[group.id] ?? "",
            label: group.name.isEmpty ? String(localized: "Group", bundle: .module) : group.name)
    }

    private func draw(_ widget: Widget) {
        host(.widget, widget.id).show(
            length: nil, symbol: widget.drawnSymbol, title: widget.badge,
            label: widget.badge.isEmpty ? widget.action.effective.title : widget.badge)
    }

    private func retitle() {
        for group in items.groups {
            let title = ItemGroup.badge(
                present: BarMembers.members(of: group, reading: lastReading, running: lastRunning).count)
            if titles[group.id] != title {
                titles[group.id] = title
                draw(group)
            }
        }
    }

    private func clicked(_ kind: OwnItemKind, _ id: UUID) {
        let anchor = hosts[id]?.anchor
        switch kind {
        case .spacer:
            break
        case .group:
            onGroupClick?(id, anchor)
        case .widget:
            guard let widget = items.widgets.first(where: { $0.id == id }) else { return }
            onWidgetClick?(widget.action.effective, anchor)
        }
    }
}

extension WidgetAction {
    /// The action in the user's words.
    public var title: String {
        switch self.effective {
        case .toggleHidden: String(localized: "Show or Hide Hidden Items", bundle: .module)
        case .secondaryBar: String(localized: "Secondary Bar", bundle: .module)
        case .quickSearch: String(localized: "Quick Search", bundle: .module)
        case .focusMode: String(localized: "Focus Mode", bundle: .module)
        default: String(localized: "Settings", bundle: .module)
        }
    }
}

/// An `NSStatusItem` of the user's: a spacer, a group's button or a widget. It carries its accessibility identifier and
/// an autosave name with a fixed prefix (BAR-16).
public final class OwnStatusBarItem: OwnStatusItemHosting {
    public let item: NSStatusItem
    public var onClick: (() -> Void)?
    private let target = ClickTarget()

    public init(_ kind: OwnItemKind, id: UUID, nameSuffix: String) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = kind.autosaveName(id, suffix: nameSuffix)
        if let button = item.button {
            button.setAccessibilityIdentifier(kind.identifier(id))
            button.target = target
            button.action = #selector(ClickTarget.clicked(_:))
        }
        target.onClick = { [weak self] in self?.onClick?() }
    }

    public func show(length: Double?, symbol: String?, title: String, label: String) {
        item.length = length.map { CGFloat($0) } ?? NSStatusItem.variableLength
        guard let button = item.button else { return }
        button.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: label) }
        button.image?.isTemplate = true
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.title = title
        button.setAccessibilityLabel(label)
    }

    public var anchor: BarAnchor? {
        guard let window = item.button?.window, window.frame.minX != 0, let screen = window.screen else { return nil }
        return BarAnchor(frame: ScreenRect(window.frame), display: DisplayMetrics(screen))
    }

    public func remove(clearingPosition: Bool) {
        if clearingPosition {
            item.autosaveName = nil
        }
        NSStatusBar.system.removeStatusItem(item)
    }

    /// The button's target: AppKit holds it weakly, so the item keeps it.
    private final class ClickTarget: NSObject {
        var onClick: (() -> Void)?

        @objc func clicked(_ sender: Any?) {
            onClick?()
        }
    }
}

extension DisplayMetrics {
    /// A display as AppKit reports it.
    public init(_ screen: NSScreen) {
        self.init(
            frame: ScreenRect(screen.frame), visibleFrame: ScreenRect(screen.visibleFrame),
            safeAreaTop: Double(screen.safeAreaInsets.top),
            auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea.map(ScreenRect.init),
            auxiliaryTopRightArea: screen.auxiliaryTopRightArea.map(ScreenRect.init),
            name: screen.localizedName)
    }
}
