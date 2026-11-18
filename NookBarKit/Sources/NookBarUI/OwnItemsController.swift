import AppKit
import Foundation
import NookBarCore
import Observation

/// One of the user's status items of NookBar's, as `OwnItemsController` sees it (R5, R6, R10): tests stand in a fake;
/// the app wraps `NSStatusItem` in `OwnStatusBarItem`.
@MainActor
public protocol OwnStatusItemHosting: AnyObject {
    /// Draws the item: a fixed `length` for a spacer (nil for one that fits its content), a spacer `style`, an SF Symbol,
    /// a title, and the label VoiceOver reads.
    func show(length: Double?, style: SpacerStyle, symbol: String?, title: String, label: String)
    var onClick: (() -> Void)? { get set }
    var onHoverChanged: ((Bool) -> Void)? { get set }
    /// Where the item is, for the secondary bar it opens; nil before AppKit has placed it.
    var anchor: BarAnchor? { get }
    /// Takes the item out of the menu bar; `clearingPosition` sets its autosave name to nil first, so that macOS forgets
    /// its place (BAR-16).
    func remove(clearingPosition: Bool)
}

extension OwnStatusItemHosting {
    public func show(length: Double?, symbol: String?, title: String, label: String) {
        show(length: length, style: .blank, symbol: symbol, title: title, label: label)
    }

    public var onHoverChanged: ((Bool) -> Void)? {
        get { nil }
        set {}
    }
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
    /// Whether NookBar is actively moving items in the menu bar (`A5`).
    var isArranging: Bool { get }
    /// Queues a move of `key` to the front of `zone`, as Settings › Menu Bar's arrangement does.
    func move(_ key: ItemKey, to zone: Zone)
}

extension ItemMoving {
    public var isArranging: Bool { false }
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
    @ObservationIgnored public var onGroupHover: ((UUID, BarAnchor?) -> Void)?
    @ObservationIgnored public var onWidgetClick: ((WidgetAction, BarAnchor?) -> Void)?
    @ObservationIgnored public var onOwnItemRemoved: ((ItemKey) -> Void)?
    @ObservationIgnored public var onItemsChanged: (() -> Void)?
    /// Called when an own item's `NSStatusItem` is added on the bar, so `MenuBarModel` scans even if zones were already `.allShown` (`U4`).
    @ObservationIgnored public var onStructureChanged: ((UUID) -> Void)?
    @ObservationIgnored public var onEvent: ((BarEvent) -> Void)?

    @ObservationIgnored private let store: any OwnItemsStoring
    @ObservationIgnored private let makeItem: (OwnItemKind, UUID) -> any OwnStatusItemHosting
    @ObservationIgnored private let mover: any ItemMoving
    @ObservationIgnored private let showEveryZone: () -> Void
    @ObservationIgnored private let hoverDelay: () -> Int
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var hosts: [UUID: any OwnStatusItemHosting] = [:]
    @ObservationIgnored private var hostKinds: [UUID: OwnItemKind] = [:]
    @ObservationIgnored private var titles: [UUID: String] = [:]
    @ObservationIgnored private var hoverTasks: [UUID: Task<Void, Never>] = [:]

    public init(
        store: any OwnItemsStoring,
        makeItem: @escaping (OwnItemKind, UUID) -> any OwnStatusItemHosting,
        mover: any ItemMoving,
        showEveryZone: @escaping () -> Void,
        hoverDelay: @escaping () -> Int = { PointerReveal.defaultDelay },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.store = store
        self.makeItem = makeItem
        self.mover = mover
        self.showEveryZone = showEveryZone
        self.hoverDelay = hoverDelay
        self.sleep = sleep
        items = store.items
    }

    /// Horizontal spans (`minX...maxX`) of placed active own items for `ItemDrag` anchor resolution (`SPEC-001` R1).
    public var ownItemSpans: [ItemKey: ClosedRange<Double>] {
        var spans: [ItemKey: ClosedRange<Double>] = [:]
        func add(_ kind: OwnItemKind, _ id: UUID) {
            guard let frame = hosts[id]?.anchor?.frame, frame.width > 0 else { return }
            spans[ItemKey.ownItem(kind, id: id)] = frame.minX...frame.maxX
        }
        for spacer in items.spacers { add(.spacer, spacer.id) }
        for group in items.groups { add(.group, group.id) }
        for widget in items.widgets where widget.isEnabled { add(.widget, widget.id) }
        return spans
    }

    private static let placePollsPerItem = 50
    private static let placePollGap: Duration = .milliseconds(20)

    /// Makes the status items of `layout.json` one by one, waiting for each to leave x = 0 before starting the next.
    /// A quit that came first (`removeAll`) still holds: nothing is made (review F5).
    public func start() async {
        guard !stopped else { return }
        for spacer in items.spacers {
            guard !Task.isCancelled, !stopped else { return }
            draw(spacer)
            await waitPlaced(id: spacer.id)
        }
        for group in items.groups {
            guard !Task.isCancelled, !stopped else { return }
            draw(group)
            await waitPlaced(id: group.id)
        }
        for widget in items.widgets where widget.isEnabled {
            guard !Task.isCancelled, !stopped else { return }
            draw(widget)
            await waitPlaced(id: widget.id)
        }
        guard !Task.isCancelled, !stopped else { return }
        onEvent?(
            .madeOwnItems(
                spacers: items.spacers.count, groups: items.groups.count,
                widgets: items.widgets.count(where: \.isEnabled)))
    }

    private func waitPlaced(id: UUID) async {
        for _ in 0..<Self.placePollsPerItem {
            guard !Task.isCancelled, !stopped, hosts[id]?.anchor == nil else { return }
            do {
                try await pause(sleep, for: Self.placePollGap)
            } catch {
                return
            }
        }
    }

    @discardableResult
    public func addSpacer(
        width: Double = SpacerWidth.standard, style: SpacerStyle = .blank, showingZones: Bool = true
    ) -> UUID {
        let spacer = Spacer(width: width, style: style)
        items.spacers.append(spacer)
        save()
        draw(spacer)
        if showingZones {
            // macOS puts a new item at the left end, maybe in a collapsed zone: every zone shows, so that the user can
            // ⌘-drag it in place (R5, Q9).
            showEveryZone()
        }
        onStructureChanged?(spacer.id)
        return spacer.id
    }

    public func setWidth(_ width: Double, ofSpacer id: UUID) {
        guard let index = items.spacers.firstIndex(where: { $0.id == id }) else { return }
        items.spacers[index].width = SpacerWidth.clamped(width)
        save()
        draw(items.spacers[index])
    }

    public func setStyle(_ style: SpacerStyle, ofSpacer id: UUID) {
        guard let index = items.spacers.firstIndex(where: { $0.id == id }) else { return }
        items.spacers[index].style = style
        save()
        draw(items.spacers[index])
    }

    public func removeSpacer(_ id: UUID) {
        guard items.spacers.contains(where: { $0.id == id }) else { return }
        items.spacers.removeAll { $0.id == id }
        save()
        removeHost(id, clearingPosition: true)
        onOwnItemRemoved?(ItemKey.ownItem(.spacer, id: id))
    }

    @discardableResult
    public func addGroup(
        name: String, symbol: String = ItemGroup.standardSymbol, showingZones: Bool = true
    ) -> UUID {
        let group = ItemGroup(name: name, symbol: symbol)
        items.groups.append(group)
        save()
        draw(group)
        if showingZones {
            showEveryZone()
        }
        onStructureChanged?(group.id)
        return group.id
    }

    public func rename(group id: UUID, to name: String) {
        guard let index = items.groups.firstIndex(where: { $0.id == id }) else { return }
        let group = items.groups[index]
        items.groups[index] = ItemGroup(
            id: id, name: name, symbol: group.symbol, showsName: group.showsName, showsBadge: group.showsBadge,
            opensOnHover: group.opensOnHover, customOrder: group.customOrder, members: group.members,
            otherFields: group.otherFields)
        save()
        draw(items.groups[index])
    }

    public func updateGroup(_ group: ItemGroup) {
        guard let index = items.groups.firstIndex(where: { $0.id == group.id }) else { return }
        let existing = items.groups[index]
        items.groups[index] = ItemGroup(
            id: group.id, name: group.name, symbol: group.symbol, showsName: group.showsName,
            showsBadge: group.showsBadge, opensOnHover: group.opensOnHover, customOrder: group.customOrder,
            members: group.members, otherFields: existing.otherFields)
        if !items.groups[index].opensOnHover {
            cancelHover(group.id)
        }
        save()
        draw(items.groups[index])
    }

    public func moveMember(inGroup id: UUID, from source: Int, to destination: Int) {
        guard let index = items.groups.firstIndex(where: { $0.id == id }) else { return }
        items.groups[index].moveMember(from: source, to: destination)
        save()
        draw(items.groups[index])
    }

    /// Removes a group; its members go back to their zones. Non-empty groups require full drag permission, while empty
    /// groups delete freely unless the active profile is held (R5, R6 of slice 8, SPEC-006 R6).
    @discardableResult
    public func removeGroup(_ id: UUID) -> Refusal? {
        guard let group = items.groups.first(where: { $0.id == id }) else { return nil }
        if let held = heldRefusal() {
            return refuse(held)
        }
        if !group.members.isEmpty, let refusal = dragRefusal() {
            return refuse(refusal)
        }
        refusal = nil
        items.groups.removeAll { $0.id == id }
        save()
        for member in group.members {
            mover.move(member.key, to: member.previousZone)
        }
        removeHost(id, clearingPosition: true)
        titles[id] = nil
        onOwnItemRemoved?(ItemKey.ownItem(.group, id: id))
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

    /// Why NookBar may not move a group's items right now, or nil.
    private func dragRefusal() -> Refusal? {
        if let held = heldRefusal() { return held }
        if !mover.accessibilityAllowed { return .noAccessibility }
        if mover.recordsDrags { return .recording }
        if !mover.canDrag { return .cannotPost }
        return nil
    }

    private func refuse(_ refusal: Refusal) -> Refusal {
        self.refusal = refusal
        onEvent?(.memberRefused(refusal))
        return refusal
    }

    private func memberRefusal(_ key: ItemKey, reading: MenuBarReading?, running: Set<String>) -> Refusal? {
        if let refusal = dragRefusal() { return refusal }
        if items.group(containing: key) != nil { return .inAnotherGroup }
        guard candidates(in: reading, running: running).contains(where: { $0.key == key }) else { return .notMovable }
        // Slice 5's move refuses a bar with an item known only by its place; the member would be saved but never move.
        guard let reading, case .success = ArrangementPlanner.read(reading.identities, zonesShown: reading.zonesShown)
        else { return .cannotPlan }
        return nil
    }

    /// Takes `key` out of its group and moves it back to the zone it came from (R6.c); refused while NookBar cannot
    /// drag items or the active profile is held (R5, R6 of slice 8, SPEC-006 R6).
    @discardableResult
    public func removeMember(_ key: ItemKey) -> Refusal? {
        if let refusal = dragRefusal() {
            return refuse(refusal)
        }
        guard let index = items.groups.firstIndex(where: { $0.members.contains { $0.key == key } }),
            let member = items.groups[index].members.first(where: { $0.key == key })
        else { return nil }
        refusal = nil
        items.groups[index].members.removeAll { $0.key == key }
        save()
        mover.move(key, to: member.previousZone)
        retitle()
        return nil
    }

    @discardableResult
    public func addWidget(
        symbol: String, badge: String, action: WidgetAction, isEnabled: Bool = true, showingZones: Bool = true
    ) -> UUID {
        let widget = Widget(symbol: symbol, badge: badge, action: action, isEnabled: isEnabled)
        items.widgets.append(widget)
        save()
        if widget.isEnabled {
            draw(widget)
            if showingZones {
                showEveryZone()
            }
            onStructureChanged?(widget.id)
        }
        return widget.id
    }

    @discardableResult
    public func addWidget(from template: WidgetTemplate = .secondaryBar, showingZones: Bool = true) -> UUID {
        let widget = template.makeWidget()
        items.widgets.append(widget)
        save()
        draw(widget)
        if showingZones {
            showEveryZone()
        }
        onStructureChanged?(widget.id)
        return widget.id
    }

    public func updateWidget(_ widget: Widget) {
        guard let index = items.widgets.firstIndex(where: { $0.id == widget.id }) else { return }
        let existing = items.widgets[index]
        let becameEnabled = !existing.isEnabled && widget.isEnabled
        items.widgets[index] = Widget(
            id: widget.id, symbol: widget.symbol, badge: widget.badge, action: widget.action,
            isEnabled: widget.isEnabled, otherFields: existing.otherFields)
        save()
        if items.widgets[index].isEnabled {
            draw(items.widgets[index])
            if becameEnabled {
                showEveryZone()
                onStructureChanged?(widget.id)
            }
        } else {
            removeHost(widget.id, clearingPosition: false)
        }
    }

    public func setWidgetEnabled(_ enabled: Bool, id: UUID) {
        guard var widget = items.widgets.first(where: { $0.id == id }) else { return }
        widget.isEnabled = enabled
        updateWidget(widget)
    }

    public func runWidget(_ id: UUID) {
        guard let widget = items.widgets.first(where: { $0.id == id }) else { return }
        onWidgetClick?(widget.action.effective, hosts[id]?.anchor)
    }

    public func removeWidget(_ id: UUID) {
        guard items.widgets.contains(where: { $0.id == id }) else { return }
        items.widgets.removeAll { $0.id == id }
        save()
        removeHost(id, clearingPosition: true)
        onOwnItemRemoved?(ItemKey.ownItem(.widget, id: id))
    }

    /// Titles each group's button with its members present in `reading` whose app runs (R6.d).
    public func refreshTitles(reading: MenuBarReading?, running: Set<String>) {
        lastReading = reading
        lastRunning = running
        retitle()
    }

    /// Replaces the entire `OwnItems` set synchronously, as on backup import (`SPEC-003` R5).
    public func replaceAll(_ next: OwnItems) {
        guard !stopped else { return }
        let disabledWidgetIDs = Set(next.widgets.filter { !$0.isEnabled }.map(\.id))
        var targetKinds: [UUID: OwnItemKind] = [:]
        for spacer in next.spacers { targetKinds[spacer.id] = .spacer }
        for group in next.groups { targetKinds[group.id] = .group }
        for widget in next.widgets where widget.isEnabled { targetKinds[widget.id] = .widget }
        for id in Array(hosts.keys) {
            if let nextKind = targetKinds[id], hostKinds[id] == nextKind {
                continue
            }
            cancelHover(id)
            titles[id] = nil
            removeHost(id, clearingPosition: !disabledWidgetIDs.contains(id))
        }
        items = next
        save()
        for spacer in items.spacers {
            draw(spacer)
        }
        for group in items.groups {
            if !group.opensOnHover {
                cancelHover(group.id)
            }
            draw(group)
        }
        for widget in items.widgets where widget.isEnabled {
            draw(widget)
        }
        retitle()
    }

    /// Quitting: every item leaves the menu bar, keeping its autosave name (R5.c).
    public func removeAll() {
        stopped = true
        for task in hoverTasks.values {
            task.cancel()
        }
        hoverTasks = [:]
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
        onItemsChanged?()
    }

    private func host(_ kind: OwnItemKind, _ id: UUID) -> any OwnStatusItemHosting {
        if let host = hosts[id], hostKinds[id] == kind {
            return host
        }
        if hosts[id] != nil {
            removeHost(id, clearingPosition: true)
        }
        let host = makeItem(kind, id)
        host.onClick = { [weak self] in self?.clicked(kind, id) }
        if kind == .group {
            host.onHoverChanged = { [weak self] hovering in
                self?.groupHoverChanged(id, hovering: hovering)
            }
        }
        hosts[id] = host
        hostKinds[id] = kind
        return host
    }

    private func cancelHover(_ id: UUID) {
        hoverTasks[id]?.cancel()
        hoverTasks[id] = nil
    }

    private func groupHoverChanged(_ id: UUID, hovering: Bool) {
        cancelHover(id)
        guard hovering, !stopped, !mover.isArranging,
            let group = items.groups.first(where: { $0.id == id }), group.opensOnHover
        else {
            return
        }
        let delay = Duration.milliseconds(PointerReveal.clamped(hoverDelay()))
        let sleep = sleep
        hoverTasks[id] = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: delay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, !self.stopped, !self.mover.isArranging,
                let current = self.items.groups.first(where: { $0.id == id }), current.opensOnHover
            else { return }
            self.hoverTasks[id] = nil
            let anchor = self.hosts[id]?.anchor
            if let onGroupHover = self.onGroupHover {
                onGroupHover(id, anchor)
            } else {
                self.onGroupClick?(id, anchor)
            }
        }
    }

    private func removeHost(_ id: UUID, clearingPosition: Bool) {
        cancelHover(id)
        hosts[id]?.remove(clearingPosition: clearingPosition)
        hosts[id] = nil
        hostKinds[id] = nil
    }

    private func draw(_ spacer: Spacer) {
        host(.spacer, spacer.id).show(
            length: spacer.width, style: spacer.style, symbol: nil, title: "",
            label: String(localized: "Spacer", bundle: .module))
    }

    private func presentCount(for group: ItemGroup) -> Int {
        BarMembers.members(of: group, reading: lastReading, running: lastRunning).count
    }

    private func draw(_ group: ItemGroup) {
        let title = group.buttonTitle(present: presentCount(for: group))
        titles[group.id] = title
        host(.group, group.id).show(
            length: nil, style: .blank, symbol: group.symbol, title: title,
            label: group.name.isEmpty ? String(localized: "Group", bundle: .module) : group.name)
    }

    private func draw(_ widget: Widget) {
        guard widget.isEnabled else { return }
        host(.widget, widget.id).show(
            length: nil, style: .blank, symbol: widget.drawnSymbol, title: widget.badge,
            label: widget.badge.isEmpty ? widget.action.effective.title : widget.badge)
    }

    private func retitle() {
        for group in items.groups {
            let title = group.buttonTitle(present: presentCount(for: group))
            if titles[group.id] != title {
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
    public var onHoverChanged: ((Bool) -> Void)? {
        didSet { hoverView.onHoverChanged = onHoverChanged }
    }
    private let target = ClickTarget()
    private let hoverView = HoverOverlayView()

    public init(
        _ kind: OwnItemKind, id: UUID, nameSuffix: String, isTagged: @escaping (NSEvent) -> Bool = { _ in false }
    ) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = kind.autosaveName(id, suffix: nameSuffix)
        target.isTagged = isTagged
        hoverView.isTagged = isTagged
        if let button = item.button {
            button.setAccessibilityIdentifier(kind.identifier(id))
            button.target = target
            button.action = #selector(ClickTarget.clicked(_:))
            hoverView.frame = button.bounds
            hoverView.autoresizingMask = [.width, .height]
            button.addSubview(hoverView)
        }
        target.onClick = { [weak self] in self?.onClick?() }
    }

    public func show(length: Double?, style: SpacerStyle, symbol: String?, title: String, label: String) {
        item.length = length.map { CGFloat($0) } ?? NSStatusItem.variableLength
        guard let button = item.button else { return }
        if let symbol {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            button.image?.isTemplate = true
        } else if length != nil {
            button.image = Self.spacerImage(for: style, label: label)
        } else {
            button.image = nil
        }
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.title = title
        button.setAccessibilityLabel(label)
    }

    private static func spacerImage(for style: SpacerStyle, label: String) -> NSImage? {
        switch style {
        case .blank:
            return nil
        case .line:
            let image = NSImage(size: NSSize(width: 4, height: 14), flipped: false) { _ in
                NSColor.labelColor.withAlphaComponent(0.55).setFill()
                NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1, width: 1, height: 12), xRadius: 0.5, yRadius: 0.5).fill()
                return true
            }
            image.isTemplate = true
            image.accessibilityDescription = label
            return image
        case .dot:
            let image = NSImage(size: NSSize(width: 6, height: 6), flipped: false) { _ in
                NSColor.labelColor.withAlphaComponent(0.65).setFill()
                NSBezierPath(ovalIn: NSRect(x: 1.25, y: 1.25, width: 3.5, height: 3.5)).fill()
                return true
            }
            image.isTemplate = true
            image.accessibilityDescription = label
            return image
        }
    }

    public var anchor: BarAnchor? {
        guard let window = item.button?.window, window.frame.minX != 0, let screen = window.screen else { return nil }
        return BarAnchor(frame: ScreenRect(window.frame), display: DisplayMetrics(screen))
    }

    public func remove(clearingPosition: Bool) {
        hoverView.onHoverChanged = nil
        if clearingPosition {
            item.autosaveName = nil
        }
        NSStatusBar.system.removeStatusItem(item)
    }

    /// The button's target: AppKit holds it weakly, so the item keeps it.
    private final class ClickTarget: NSObject {
        var onClick: (() -> Void)?
        var isTagged: (NSEvent) -> Bool = { _ in false }

        @objc func clicked(_ sender: Any?) {
            if let event = NSApp.currentEvent, isTagged(event) { return }
            onClick?()
        }
    }

    /// Transparent tracking subview that forwards pointer enter/exit without intercepting clicks or drags.
    private final class HoverOverlayView: NSView {
        var onHoverChanged: ((Bool) -> Void)?
        var isTagged: (NSEvent) -> Bool = { _ in false }
        private var tracking: NSTrackingArea?

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking {
                removeTrackingArea(tracking)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }

        override func mouseEntered(with event: NSEvent) {
            guard !isTagged(event) else { return }
            onHoverChanged?(true)
        }

        override func mouseExited(with event: NSEvent) {
            guard !isTagged(event) else { return }
            onHoverChanged?(false)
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
