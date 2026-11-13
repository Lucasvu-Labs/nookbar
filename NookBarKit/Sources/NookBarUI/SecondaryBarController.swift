import Foundation
import NookBarCore
import Observation

/// Where the status item that opened the secondary bar is (BAR-17, R1): its window's frame in AppKit's screen points
/// and the display it is on.
public struct BarAnchor: Equatable, Sendable {
    public var frame: ScreenRect
    public var display: DisplayMetrics

    public init(frame: ScreenRect, display: DisplayMetrics) {
        self.frame = frame
        self.display = display
    }

    /// Where a shortcut opens the secondary bar (R5 of slice 7): under NookBar's icon when it shows on the display under
    /// the pointer, otherwise `MenuBarGeometry.panelMargin` from the right end of that display's menu bar; nil without
    /// a display.
    public static func forShortcut(
        icon: BarAnchor?, iconShown: Bool, pointer: ScreenPoint, displays: [DisplayMetrics]
    ) -> BarAnchor? {
        guard let display = display(under: pointer, in: displays) else { return nil }
        if let icon, iconShown, icon.display.frame == display.frame {
            return icon
        }
        return rightEnd(of: display)
    }

    /// The display under `pointer` (AppKit's coordinates), or the main display when none holds it, for the secondary bar
    /// and Quick Search a shortcut opens (R1, R5 of slice 7).
    public static func display(under pointer: ScreenPoint, in displays: [DisplayMetrics]) -> DisplayMetrics? {
        let underPointer = displays.first { display in
            let frame = display.frame
            return pointer.x >= frame.minX && pointer.x <= frame.maxX && pointer.y >= frame.minY
                && pointer.y <= frame.maxY
        }
        return underPointer ?? displays.first
    }

    /// Where a click on one of NookBar's status items (its icon, a widget, a group's button) opens the secondary bar, and
    /// so which display the click came from (R4 of slice 10, BAR-17): the display whose menu bar the pointer is on, under
    /// the item's place there, as far from that display's right edge as the item's window is from the right edge of its
    /// own display (Q1, Q7); the item's window when the pointer is on no menu bar.
    public static func forClick(item: BarAnchor?, pointer: ScreenPoint, displays: [DisplayMetrics]) -> BarAnchor? {
        guard let item else { return nil }
        guard
            let display = displays.first(where: { display in
                let frame = display.frame
                let barHeight = max(MenuBarGeometry.barHeight(of: display), MenuBarGeometry.leastBarHeight)
                return pointer.x >= frame.minX && pointer.x < frame.maxX && pointer.y <= frame.maxY
                    && pointer.y >= frame.maxY - barHeight
            })
        else { return item }
        let shift = display.frame.maxX - item.display.frame.maxX
        let rise = display.frame.maxY - item.display.frame.maxY
        return BarAnchor(
            frame: ScreenRect(
                x: item.frame.x + shift, y: item.frame.y + rise, width: item.frame.width, height: item.frame.height),
            display: display)
    }

    /// `MenuBarGeometry.panelMargin` from the right end of `display`'s menu bar, for an opening no status item anchors.
    static func rightEnd(of display: DisplayMetrics) -> BarAnchor {
        BarAnchor(
            frame: ScreenRect(
                x: display.frame.maxX - MenuBarGeometry.panelMargin, y: display.frame.maxY, width: 0, height: 0),
            display: display)
    }
}

/// What the secondary bar shows (R1, R2, R3): its members, each with its picture when there is one, and a notice.
public struct BarContent: Equatable {
    public struct Cell: Equatable, Identifiable {
        public var key: ItemKey
        /// For the cell's help text only: never logged or copied.
        public var appName: String
        /// The cell's width (`SecondaryBarLayout.cellWidth`).
        public var width: Double
        public var picture: ItemPicture?

        public var id: ItemKey { key }

        public init(key: ItemKey, appName: String, width: Double, picture: ItemPicture? = nil) {
            self.key = key
            self.appName = appName
            self.width = width
            self.picture = picture
        }
    }

    public var cells: [Cell]
    public var notice: ClickReason?

    public init(cells: [Cell], notice: ClickReason? = nil) {
        self.cells = cells
        self.notice = notice
    }
}

/// The secondary bar's window: `SecondaryBarPanel` in the app, a fake in tests.
@MainActor
public protocol BarPresenting: AnyObject {
    /// Shows `content` under `anchor`, sliding in unless Reduce Motion is on; again while shown, it only changes.
    func present(_ content: BarContent, anchor: BarAnchor)
    func dismiss()
    /// A click on a member, with its button.
    var onClick: ((ItemKey, ClickButton) -> Void)? { get set }
    /// Open Settings on an Accessibility notice.
    var onOpenSettings: (() -> Void)? { get set }
    /// A click outside the bar, or Escape while NookBar is active.
    var onDismissRequest: ((SecondaryBarController.CloseReason) -> Void)? { get set }
}

/// What the secondary bar needs of the zones for a click on NookBar's icon (R8), with the display the click came from
/// (HIDE-09, R4 of slice 10).
@MainActor
public protocol ZoneClicking: AnyObject {
    var visibility: ZoneVisibility { get }
    func click(_ action: IconClick.Action, from display: DisplayKey?)
}

/// What the secondary bar tells the log (DIAG-03): numbers and case names only, never a key, a name or a bundle.
public enum BarEvent: Equatable, Sendable {
    /// The bar opened on the display at `display` (R7 of slice 10), when known.
    case opened(SecondaryBarController.Opening, members: Int, pictures: Int, display: DisplayPosition? = nil)
    case closed(SecondaryBarController.CloseReason)
    /// A click on the icon opened the bar instead of the zones, as their items do not fit (R8).
    case openedForRoom
    case clicked(ClickResult, readings: Int)
    case pictures(Int)
    case madeOwnItems(spacers: Int, groups: Int, widgets: Int)
    case removedOwnItems(Int)
    case memberRefused(OwnItemsController.Refusal)

    public var logLine: String {
        switch self {
        case .opened(let opening, let members, let pictures, let display):
            "Opened the secondary bar for \(opening.logName)\(display.map { " on " + $0.text } ?? ""): \(members) "
                + "members, \(pictures) with a picture"
        case .closed(let reason):
            "Closed the secondary bar: \(reason.rawValue)"
        case .openedForRoom:
            "A click on NookBar's icon opened the secondary bar: the items it would show do not fit"
        case .clicked(let result, let readings):
            "Delegated click: \(result.logName) after \(readings) readings"
        case .pictures(let count):
            "Took \(count) pictures of items"
        case .madeOwnItems(let spacers, let groups, let widgets):
            "Made NookBar's own items: \(spacers) spacers, \(groups) groups, \(widgets) widgets"
        case .removedOwnItems(let count):
            "Removed NookBar's \(count) own items"
        case .memberRefused(let refusal):
            "Did not add an item to a group: \(refusal.rawValue)"
        }
    }
}

/// The secondary bar (BAR-01 to BAR-04, BAR-12, BAR-14, BAR-17, HIDE-05, HIDE-06, R1, R2, R3, R8, R9, R11): which
/// members it lists, their pictures, its notices, and the routing of a click on NookBar's icon when the zones' items do
/// not fit. The window is a `BarPresenting`; delegated clicks go through `ClickDelegator`.
@Observable
public final class SecondaryBarController {
    public enum Opening: Equatable, Sendable {
        /// The items of these zones, as a click on the icon or a widget would show them.
        case zones(Set<Zone>)
        case group(UUID)

        /// The opening in words, for the log: never a group's name.
        public var logName: String {
            switch self {
            case .zones(let zones):
                zones.contains(.alwaysHidden) ? "the always-hidden and hidden zones" : "the hidden zone"
            case .group: "a group"
            }
        }
    }

    public enum CloseReason: String, Sendable {
        case outsideClick = "click-outside"
        case iconClicked = "icon-click"
        case memberClicked = "member-click"
        case spaceChanged = "space-change"
        case displaysChanged = "display-change"
        case appActivated = "app-activated"
        case escape
        case quit
        /// Quick Search opened: opening either closes the other (slice 7, R1).
        case quickSearch = "quick-search"
    }

    /// Whether a bar is open on some display; `opening`, `members` and `notice` are those of the bar opened or shown
    /// last (R5 of slice 10).
    public private(set) var isOpen = false
    public private(set) var opening: Opening?
    public private(set) var members: [BarMember] = []
    public private(set) var notice: ClickReason?
    /// Pictures of items, in memory only (INV3).
    public private(set) var pictures: [ItemKey: ItemPicture] = [:]
    /// The last full reading, which places members in their zones.
    public private(set) var lastFullReading: MenuBarReading?

    /// Whether the bar shows pictures of items (R2), in `settings.json`; off clears them.
    public var itemPictures: Bool {
        get {
            access(keyPath: \.itemPictures)
            return settings.settings.secondaryBar.itemPictures
        }
        set {
            guard newValue != settings.settings.secondaryBar.itemPictures else { return }
            withMutation(keyPath: \.itemPictures) {
                var changed = settings.settings
                changed.secondaryBar.itemPictures = newValue
                settings.update(changed)
            }
            if !newValue {
                // Off forgets every picture (INV3).
                capture?.cancel()
                capture = nil
                pictures = [:]
                presentAll()
            }
        }
    }

    /// Reads the setting again, as after Reset All Settings.
    public func reloadSettings() {
        withMutation(keyPath: \.itemPictures) {}
        if !itemPictures {
            pictures = [:]
        }
    }

    @ObservationIgnored public var onEvent: ((BarEvent) -> Void)?
    /// Called as the bar opens, so that Quick Search closes (slice 7, R1).
    @ObservationIgnored public var onOpen: (() -> Void)?
    /// Opens Settings at a section, or at the one shown last: Permissions from the bar's Accessibility notice, the last
    /// one from a widget.
    @ObservationIgnored public var onOpenSettings: ((SettingsSection?) -> Void)?

    @ObservationIgnored private let settings: any SettingsStoring
    @ObservationIgnored private let zones: any ZoneClicking
    @ObservationIgnored public let delegator: ClickDelegator
    @ObservationIgnored private let scanner: any ScannerConnecting
    @ObservationIgnored private let apps: any RunningAppsListing
    @ObservationIgnored private let capturer: any ItemPictureCapturing
    @ObservationIgnored private let screenRecordingGranted: () -> Bool
    @ObservationIgnored private let accessibilityGranted: () -> Bool
    @ObservationIgnored private let zonesShown: () -> Bool
    @ObservationIgnored private let menuBarOwner: () -> Int32?
    @ObservationIgnored private let displays: () -> [DisplayMetrics]
    @ObservationIgnored private let ownItems: () -> OwnItems
    @ObservationIgnored private let makePresenter: () -> any BarPresenting
    /// The display a bar is on, by its key; a display NookBar has no key for is one slot of its own.
    private struct Slot: Hashable {
        var display: DisplayKey?
    }

    /// One display's bar while it is open (R5 of slice 10).
    private struct OpenBar {
        var opening: Opening
        var anchor: BarAnchor
        var notice: ClickReason?
        var members: [BarMember] = []
    }

    /// Each display's window, made when its bar first shows.
    @ObservationIgnored private var presenters: [Slot: any BarPresenting] = [:]
    /// The bars that are open, one per display at most.
    @ObservationIgnored private var bars: [Slot: OpenBar] = [:]
    /// The bar opened or shown last, which `opening`, `members` and `notice` follow.
    @ObservationIgnored private var front: Slot?
    @ObservationIgnored private var capture: Task<Void, Never>?
    /// The most pictures NookBar keeps; past it, pictures of items the newest reading lacks go first.
    public static let picturesKept = 200

    public init(
        settings: any SettingsStoring,
        zones: any ZoneClicking,
        delegator: ClickDelegator,
        scanner: any ScannerConnecting,
        apps: any RunningAppsListing,
        pictures: any ItemPictureCapturing,
        screenRecordingGranted: @escaping () -> Bool,
        accessibilityGranted: @escaping () -> Bool,
        zonesShown: @escaping () -> Bool,
        menuBarOwner: @escaping () -> Int32?,
        displays: @escaping () -> [DisplayMetrics],
        ownItems: @escaping () -> OwnItems,
        presenter: @escaping () -> any BarPresenting
    ) {
        self.settings = settings
        self.zones = zones
        self.delegator = delegator
        self.scanner = scanner
        self.apps = apps
        self.capturer = pictures
        self.screenRecordingGranted = screenRecordingGranted
        self.accessibilityGranted = accessibilityGranted
        self.zonesShown = zonesShown
        self.menuBarOwner = menuBarOwner
        self.displays = displays
        self.ownItems = ownItems
        self.makePresenter = presenter
        delegator.onFinished = { [weak self] result, readings in
            self?.onEvent?(.clicked(result, readings: readings))
        }
    }

    /// Takes a reading of the menu bar: a full one places the members and, with pictures on and Screen Recording
    /// granted, gives new pictures (R2).
    public func noteReading(_ reading: MenuBarReading, mainMenuBarOnScreen: Bool) {
        guard reading.placesEveryZone(mainMenuBarOnScreen: mainMenuBarOnScreen) else { return }
        lastFullReading = reading
        presentAll()
        takePictures(from: reading)
    }

    /// Opens the bar with `opening`'s members under `anchor`, or under the main display's right end without one;
    /// again while open, it shows the new opening.
    public func open(_ opening: Opening, anchor: BarAnchor?, notice: ClickReason? = nil) {
        guard let anchor = anchor ?? defaultAnchor() else { return }
        onOpen?()
        let slot = slot(of: anchor)
        bars[slot] = OpenBar(opening: opening, anchor: anchor, notice: notice)
        front = slot
        present(slot)
        sync()
        let shown = bars[slot]?.members ?? []
        onEvent?(
            .opened(
                opening, members: shown.count, pictures: shown.count { pictures[$0.key] != nil },
                display: DisplayPosition.of(slot.display, in: displays())))
    }

    /// Whether the bar of `display` is open (R5 of slice 10).
    public func isOpen(on display: DisplayKey?) -> Bool {
        bars[Slot(display: display)] != nil
    }

    /// Closes the bar of `display` alone (R5 of slice 10).
    public func close(_ reason: CloseReason, on display: DisplayKey?) {
        close(reason, in: Slot(display: display))
    }

    /// Closes every bar (R5 of slice 10): a Space or display change, another app, Escape, Quick Search, quitting.
    public func close(_ reason: CloseReason) {
        guard !bars.isEmpty else { return }
        for slot in bars.keys {
            presenters[slot]?.dismiss()
        }
        bars = [:]
        front = nil
        sync()
        onEvent?(.closed(reason))
    }

    private func close(_ reason: CloseReason, in slot: Slot) {
        guard bars.removeValue(forKey: slot) != nil else { return }
        presenters[slot]?.dismiss()
        if front == slot {
            front = bars.keys.first
        }
        sync()
        onEvent?(.closed(reason))
    }

    /// A click on NookBar's icon or the Show/Hide widget (HIDE-06, R8): the zones open as before unless their items do
    /// not fit, when the bar opens instead; with the bar open, the click closes it.
    public func iconClicked(_ action: IconClick.Action, anchor: BarAnchor?) async {
        // HIDE-09 (R4, R5 of slice 10): the click came from the display it anchors on, whose bar it closes when open.
        let slot = anchor.map(slot(of:)) ?? Slot(display: nil)
        if bars[slot] != nil, action != .openMenu {
            close(.iconClicked, in: slot)
            return
        }
        guard let shown = Self.zones(shownBy: action, visibility: zones.visibility), accessibilityGranted(),
            let reading = lastFullReading, let leftmost = RoomCheck.leftmostX(of: shown, in: reading),
            let owner = menuBarOwner()
        else {
            zones.click(action, from: slot.display)
            return
        }
        guard let end = (try? await performMenusEnd(scanner, owner)) ?? nil else {
            zones.click(action, from: slot.display)
            return
        }
        let notch = displays().first.flatMap { MenuBarGeometry.notchSpan(of: $0) }
        if RoomCheck.fits(leftmostX: leftmost, menusEnd: end, notch: notch) {
            zones.click(action, from: slot.display)
        } else {
            onEvent?(.openedForRoom)
            open(.zones(shown), anchor: anchor)
        }
    }

    /// The zones a click would show: Hidden for a click while it is collapsed, Always hidden (with Hidden when that is
    /// collapsed too) for an Option-click; nil for a click that collapses or opens the menu.
    static func zones(shownBy action: IconClick.Action, visibility: ZoneVisibility) -> Set<Zone>? {
        switch action {
        case .toggleHidden:
            visibility.isShown(.hidden) ? nil : [.hidden]
        case .toggleAlwaysHidden:
            visibility.isShown(.alwaysHidden)
                ? nil : visibility.isShown(.hidden) ? [.alwaysHidden] : [.alwaysHidden, .hidden]
        case .openMenu:
            nil
        }
    }

    /// A click on a member (R3): refused at once, the bar stays with the reason; otherwise the bar closes and the click
    /// is delegated, and a click that could not be made opens the bar again with the reason.
    public func memberClicked(_ key: ItemKey, button: ClickButton) async {
        guard let slot = front ?? bars.keys.first else { return }
        await memberClicked(key, button: button, in: slot)
    }

    /// A click on a member of `slot`'s bar.
    private func memberClicked(_ key: ItemKey, button: ClickButton, in slot: Slot) async {
        guard let bar = bars[slot], let member = bar.members.first(where: { $0.key == key }) else { return }
        if let reason = delegator.refusal() {
            // Refused at once: the bar stays open with the reason, and the delegator, which would check again, does
            // not run, so that a click is never made with the bar still open.
            delegator.refuse(reason)
            bars[slot]?.notice = reason
            front = slot
            present(slot)
            sync()
            return
        }
        let opening = bar.opening
        let anchor = bar.anchor
        close(.memberClicked, in: slot)
        switch await delegator.click(member, button: button) {
        case .clicked, .refused(.interrupted), .failed(.interrupted):
            // A click made, or one the user's own collapse or quitting stopped: nothing to say.
            break
        case .refused(let reason), .failed(let reason):
            open(opening, anchor: anchor, notice: reason)
        }
    }

    /// A Focus Mode widget's click (R11 of slice 8): the composition root turns Focus Mode on or off.
    @ObservationIgnored public var onFocusMode: (() -> Void)?
    /// A Quick Search widget's click (R2 of SPEC-FURL-2026-11-13-004): the composition root opens or closes Quick Search.
    @ObservationIgnored public var onQuickSearch: (() -> Void)?

    /// A widget's click (R10): its action as this build runs it.
    public func perform(_ action: WidgetAction, anchor: BarAnchor?) async {
        switch action.effective {
        case .toggleHidden:
            await iconClicked(.toggleHidden, anchor: anchor)
        case .secondaryBar:
            // R5 of slice 10: the widget opens or closes the bar of the display it was clicked on.
            let slot = anchor.map(slot(of:)) ?? Slot(display: nil)
            if bars[slot] != nil {
                close(.iconClicked, in: slot)
            } else {
                open(.zones([.alwaysHidden, .hidden]), anchor: anchor)
            }
        case .focusMode:
            onFocusMode?()
        case .quickSearch:
            onQuickSearch?()
        default:
            onOpenSettings?(nil)
        }
    }

    /// A group button's click: its members, or closing the bar it opened.
    public func openGroup(_ id: UUID, anchor: BarAnchor?) {
        // R5 of slice 10: on the display it was clicked on, the same group's button closes the bar, another's switches it.
        let slot = anchor.map(slot(of:)) ?? Slot(display: nil)
        if bars[slot]?.opening == .group(id) {
            close(.iconClicked, in: slot)
        } else {
            open(.group(id), anchor: anchor)
        }
    }

    /// HIDE-05 (R9): whether auto-collapse should leave Hidden shown on a main display wider than 2560 pt.
    public func keepsHiddenShown() async -> Bool {
        guard let main = displays().first, main.frame.width > RoomCheck.wideDisplay, accessibilityGranted(),
            let reading = lastFullReading, let leftmost = RoomCheck.leftmostX(of: [.hidden], in: reading),
            let owner = menuBarOwner(), let end = (try? await performMenusEnd(scanner, owner)) ?? nil
        else { return false }
        let fits = RoomCheck.fits(leftmostX: leftmost, menusEnd: end, notch: MenuBarGeometry.notchSpan(of: main))
        return RoomCheck.keepsHiddenShown(mainDisplayWidth: main.frame.width, hiddenFits: fits)
    }

    /// Quitting: the bar closes and a click under way ends its lease.
    public func stop() {
        capture?.cancel()
        delegator.stop()
        close(.quit)
    }

    /// Copy Diagnostics' line (R7.c).
    public var diagnostics: SecondaryBarDiagnostics {
        let items = ownItems()
        return SecondaryBarDiagnostics(
            pictures: itemPictures, spacers: items.spacers.count, groups: items.groups.count,
            members: items.memberCount, widgets: items.widgets.count, lastClick: delegator.lastResult)
    }

    // MARK: - Showing

    /// The bundles of the apps running now.
    public var running: Set<String> {
        Set(apps.scanTargets().compactMap(\.bundleIdentifier))
    }

    /// Hands the window the members of the opening now, with their pictures and the notice.
    private func present(_ slot: Slot) {
        guard var bar = bars[slot] else { return }
        bar.members =
            switch bar.opening {
            case .zones(let zones):
                BarMembers.members(in: zones, reading: lastFullReading, running: running)
            case .group(let id):
                ownItems().groups.first { $0.id == id }.map {
                    BarMembers.members(of: $0, reading: lastFullReading, running: running)
                } ?? []
            }
        bars[slot] = bar
        let cells = bar.members.map { member in
            BarContent.Cell(
                key: member.key, appName: member.appName, width: SecondaryBarLayout.cellWidth(member.width),
                picture: pictures[member.key])
        }
        window(for: slot).present(BarContent(cells: cells, notice: bar.notice), anchor: bar.anchor)
    }

    /// Hands every open bar its members now, as after a reading or new pictures.
    private func presentAll() {
        for slot in bars.keys {
            present(slot)
        }
        sync()
    }

    /// `isOpen`, `opening`, `members` and `notice` from the bars, the front one's.
    private func sync() {
        let bar = front.flatMap { bars[$0] } ?? bars.values.first
        isOpen = !bars.isEmpty
        opening = bar?.opening
        members = bar?.members ?? []
        notice = bar?.notice
    }

    /// The display `anchor` is on, by the key the displays give it when the anchor's own display has none.
    private func slot(of anchor: BarAnchor) -> Slot {
        Slot(display: anchor.display.key ?? displays().first { $0.frame == anchor.display.frame }?.key)
    }

    /// `slot`'s window: a click outside it closes it alone, Escape every bar (R5 of slice 10).
    private func window(for slot: Slot) -> any BarPresenting {
        if let presenter = presenters[slot] {
            return presenter
        }
        let made = makePresenter()
        made.onClick = { [weak self] key, button in
            Task { @MainActor in await self?.memberClicked(key, button: button, in: slot) }
        }
        made.onOpenSettings = { [weak self] in
            self?.close(.memberClicked, in: slot)
            self?.onOpenSettings?(.permissions)
        }
        made.onDismissRequest = { [weak self] reason in
            if reason == .outsideClick {
                self?.close(reason, in: slot)
            } else {
                self?.close(reason)
            }
        }
        presenters[slot] = made
        return made
    }

    /// The main display's right end, for an opening no status item anchors.
    private func defaultAnchor() -> BarAnchor? {
        displays().first.map(BarAnchor.rightEnd(of:))
    }

    /// Pictures of the reading's named items, with pictures on and Screen Recording granted (R2).
    private func takePictures(from reading: MenuBarReading) {
        // A reading with every zone shown is often followed at once by a collapse (the launch's restore, the end of a
        // run): a capture made while the zones move would show the wrong bar, so it is made only while every zone
        // still shows, and dropped when they stopped showing meanwhile (R2).
        guard itemPictures, screenRecordingGranted(), zonesShown(), let main = displays().first else { return }
        var frames: [ItemKey: ScreenRect] = [:]
        for (index, identity) in reading.identities.enumerated() {
            if let key = identity.stableKey {
                frames[key] = reading.items[index].reading.frame
            }
        }
        guard !frames.isEmpty else { return }
        let menuBar = ScreenRect(
            x: main.frame.minX, y: 0, width: main.frame.width,
            height: max(MenuBarGeometry.barHeight(of: main), MenuBarGeometry.leastBarHeight))
        let capturer = capturer
        let keys = Set(frames.keys)
        capture?.cancel()
        capture = Task { @MainActor [weak self] in
            let taken = await performCapture(capturer, frames, menuBar)
            guard let self, !Task.isCancelled, self.itemPictures, self.zonesShown() else { return }
            self.pictures.merge(taken) { _, new in new }
            if self.pictures.count > Self.picturesKept {
                self.pictures = self.pictures.filter { keys.contains($0.key) }
            }
            self.onEvent?(.pictures(taken.count))
            self.presentAll()
        }
    }
}

/// A picture capture off the main actor, so that the caller comes back to it after the `await` (as `pause` does).
@concurrent
nonisolated func performCapture(
    _ capturer: any ItemPictureCapturing, _ frames: [ItemKey: ScreenRect], _ menuBar: ScreenRect
) async -> [ItemKey: ItemPicture] {
    await capturer.capture(frames, menuBar: menuBar)
}
