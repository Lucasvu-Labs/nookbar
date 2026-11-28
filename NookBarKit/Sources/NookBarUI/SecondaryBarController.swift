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
        /// Optional separate item name when an app shows several menu bar items.
        public var itemName: String?
        /// The cell's width (`SecondaryBarLayout.cellWidth` or `WellChipLayout`).
        public var width: Double
        public var picture: ItemPicture?
        public var sfSymbol: String?
        public var badgeText: String?

        public var id: ItemKey { key }

        /// Tooltip and VoiceOver title (`"App – Item"` when `itemName` adds detail, else `"App"`).
        public var tooltipText: String {
            if let itemName, !itemName.isEmpty, itemName != appName {
                return "\(appName) – \(itemName)"
            }
            return appName
        }

        public init(
            key: ItemKey, appName: String, width: Double, picture: ItemPicture? = nil, itemName: String? = nil,
            sfSymbol: String? = nil, badgeText: String? = nil
        ) {
            self.key = key
            self.appName = appName
            self.itemName = itemName
            self.width = width
            self.picture = picture
            self.sfSymbol = sfSymbol
            self.badgeText = badgeText
        }
    }

    public struct AlwaysHiddenToggle: Equatable, Sendable {
        public var isExpanded: Bool
        public var count: Int

        public init(isExpanded: Bool, count: Int) {
            self.isExpanded = isExpanded
            self.count = count
        }
    }

    public struct GroupFilterPill: Equatable, Sendable, Identifiable {
        public var id: UUID?
        public var title: String
        public var symbol: String?
        public var selected: Bool

        public init(id: UUID?, title: String, symbol: String? = nil, selected: Bool) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.selected = selected
        }
    }

    public var cells: [Cell]
    public var notice: ClickReason?
    public var alwaysHiddenToggle: AlwaysHiddenToggle?
    public var groupPills: [GroupFilterPill]
    public var styleLook: MenuBarStyle?

    public init(
        cells: [Cell], notice: ClickReason? = nil, alwaysHiddenToggle: AlwaysHiddenToggle? = nil,
        groupPills: [GroupFilterPill] = [], styleLook: MenuBarStyle? = nil
    ) {
        self.cells = cells
        self.notice = notice
        self.alwaysHiddenToggle = alwaysHiddenToggle
        self.groupPills = groupPills
        self.styleLook = styleLook
    }
}

/// The secondary bar's window: `SecondaryBarPanel` in the app, a fake in tests.
@MainActor
public protocol BarPresenting: AnyObject {
    /// Shows `content` under `anchor`, sliding in unless Reduce Motion is on; again while shown, it only changes.
    func present(_ content: BarContent, anchor: BarAnchor)
    /// Hides the bar: it ignores the mouse at once and fades out unless Reduce Motion is on; `present` during the fade
    /// takes it back from where the fade is, and the fade's late end then leaves it shown (R8 of SPEC-FURL-2026-11-28-001).
    func dismiss()
    /// A click on a member, with its button.
    var onClick: ((ItemKey, ClickButton) -> Void)? { get set }
    /// Open Settings on an Accessibility notice.
    var onOpenSettings: (() -> Void)? { get set }
    /// A click outside the bar, or Escape while NookBar is active.
    var onDismissRequest: ((SecondaryBarController.CloseReason) -> Void)? { get set }
    /// Whether the pointer is currently inside the bar's window, used for hover-dismiss coordination.
    var onPointerHoverChanged: ((Bool) -> Void)? { get set }
    /// Toggles inline Always Hidden expansion when opened for Hidden.
    var onToggleAlwaysHidden: (() -> Void)? { get set }
    /// Switches between All (`nil`) and a specific group (`UUID`) inline.
    var onSelectGroupFilter: ((UUID?) -> Void)? { get set }
}

extension BarPresenting {
    public var onPointerHoverChanged: ((Bool) -> Void)? {
        get { nil }
        set {}
    }

    public var onToggleAlwaysHidden: (() -> Void)? {
        get { nil }
        set {}
    }

    public var onSelectGroupFilter: ((UUID?) -> Void)? {
        get { nil }
        set {}
    }
}

/// What the secondary bar needs of the zones for a click on NookBar's icon (R8), with the display the click came from
/// (HIDE-09, R4 of slice 10).
@MainActor
public protocol ZoneClicking: AnyObject {
    var visibility: ZoneVisibility { get }
    var alwaysHiddenIsEmpty: Bool { get }
    func click(_ action: IconClick.Action, from display: DisplayKey?)
}

/// What the secondary bar tells the log (DIAG-03): numbers and case names only, never a key, a name or a bundle.
public enum BarEvent: Equatable, Sendable {
    /// The bar opened on the display at `display` (R7 of slice 10), when known.
    case opened(SecondaryBarController.Opening, members: Int, pictures: Int, display: DisplayPosition? = nil)
    case closed(SecondaryBarController.CloseReason)
    /// A click on the icon opened the bar instead of the zones, as their items do not fit (R8).
    case openedForRoom
    /// The room a click that would show `zones` found on the display at `display`, when known, before it opens them or
    /// the bar (R5 of SPEC-FURL-2026-11-22-003).
    case roomJudged(zones: Set<Zone>, display: DisplayPosition?, outcome: RoomOutcome)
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
        case .roomJudged(let zones, let display, let outcome):
            "Room to show " + Self.names(of: zones) + (display.map { " from " + $0.text } ?? "") + ": "
                + Self.text(of: outcome)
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

extension BarEvent {
    /// The zones in their order on the bar, by their case names (R5 of SPEC-FURL-2026-11-22-003).
    private static func names(of zones: Set<Zone>) -> String {
        [Zone.alwaysHidden, .hidden, .visible].filter(zones.contains).map(\.rawValue).joined(separator: " and ")
    }

    /// A click's room in numbers and case names only (DIAG-03).
    private static func text(of outcome: RoomOutcome) -> String {
        switch outcome {
        case .judged(let verdict):
            "leftmost x \(points(verdict.leftmostX)), needs x \(points(verdict.neededX))"
                + (verdict.notchOnly ? ", notch only" : "") + ": " + (verdict.fits ? "fits" : "does not fit")
        case .notJudged(let reason):
            "not judged (\(reason.rawValue))"
        }
    }

    /// A length in points as the log writes it, in its shortest form (`%g`, up to six significant digits): 3432 or
    /// 3456.5.
    private static func points(_ value: Double) -> String {
        String(format: "%g", value)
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
        /// Opened by pointer hover, then closed 350 ms after the pointer left menu bar and panel (SPEC-006 R3).
        case hoverExited = "hover-exit"
        /// Opened for a rule overflow and closed once the rule's hold ended (`SPEC-003` R2).
        case ruleEnded = "rule-ended"
    }

    /// Whether a bar is open on some display; `opening`, `members` and `notice` are those of the bar opened or shown
    /// last (R5 of slice 10).
    public private(set) var isOpen = false
    public private(set) var opening: Opening?
    public private(set) var members: [BarMember] = []
    public private(set) var notice: ClickReason?
    /// Pictures of items, in memory only (INV3).
    public private(set) var pictures: [ItemKey: ItemPicture] = [:]
    /// Pictures of positional macOS system items from the latest full reading (in memory only, Settings › Menu Bar).
    public private(set) var systemPictures: [Int: ItemPicture] = [:]

    /// The system items' pictures for a reading with `identities`: positions name system items only within the reading
    /// they were taken from, so another reading gets none rather than another item's picture (r2 ledger, ZoneWells).
    public func systemPictures(matching identities: [ItemIdentity]?) -> [Int: ItemPicture] {
        identities == systemPicturesIdentities ? systemPictures : [:]
    }

    /// The identities of the reading `systemPictures` were taken from, whose positions their keys are.
    @ObservationIgnored private var systemPicturesIdentities: [ItemIdentity]?
    /// The last full reading, which places members in their zones.
    public private(set) var lastFullReading: MenuBarReading?

    /// Whether clicking NookBar's icon or hovering always opens Secondary Bar instead of expanding menu bar zones.
    public var alwaysShow: Bool {
        get {
            access(keyPath: \.alwaysShow)
            return settings.settings.secondaryBar.alwaysShow
        }
        set {
            guard newValue != settings.settings.secondaryBar.alwaysShow else { return }
            withMutation(keyPath: \.alwaysShow) {
                var changed = settings.settings
                changed.secondaryBar.alwaysShow = newValue
                settings.update(changed)
            }
        }
    }

    public static let hoverDismissDelay: Duration = .milliseconds(350)

    /// Whether the bar shows pictures of items (R2), in `settings.json`; off clears them and remembers the choice.
    public var itemPictures: Bool {
        get {
            access(keyPath: \.itemPictures)
            return settings.settings.secondaryBar.itemPictures
        }
        set {
            let needsChoice = settings.settings.secondaryBar.itemPicturesChosen != true
            guard newValue != settings.settings.secondaryBar.itemPictures || needsChoice else { return }
            withMutation(keyPath: \.itemPictures) {
                var changed = settings.settings
                changed.secondaryBar.itemPictures = newValue
                changed.secondaryBar.itemPicturesChosen = true
                settings.update(changed)
            }
            if !newValue {
                // Off forgets every picture (INV3).
                capture?.cancel()
                capture = nil
                pictures = [:]
                systemPictures = [:]
                presentAll()
            }
        }
    }

    /// Auto-enables `itemPictures` once Screen Recording is granted when the user has never set the toggle.
    private func ensurePicturesEnabledIfGranted() {
        guard !settings.settings.secondaryBar.itemPictures,
            settings.settings.secondaryBar.itemPicturesChosen != true,
            screenRecordingGranted()
        else { return }
        withMutation(keyPath: \.itemPictures) {
            var changed = settings.settings
            changed.secondaryBar.itemPictures = true
            settings.update(changed)
        }
    }

    /// Reads the setting again, as after Reset All Settings or a permission change.
    public func reloadSettings() {
        ensurePicturesEnabledIfGranted()
        withMutation(keyPath: \.alwaysShow) {}
        withMutation(keyPath: \.itemPictures) {}
        if !itemPictures {
            capture?.cancel()
            capture = nil
            pictures = [:]
            systemPictures = [:]
            presentAll()
        } else if let lastFullReading {
            takePictures(from: lastFullReading)
        }
    }

    @ObservationIgnored public var onEvent: ((BarEvent) -> Void)?
    /// Called as the bar opens, so that Quick Search closes (slice 7, R1).
    @ObservationIgnored public var onOpen: (() -> Void)?
    /// Opens Settings at a section, or at the one shown last: Permissions from the bar's Accessibility notice, the last
    /// one from a widget.
    @ObservationIgnored public var onOpenSettings: ((SettingsSection?) -> Void)?
    @ObservationIgnored public var iconAnchor: () -> BarAnchor? = { nil }
    /// Notifies `RulesController` when a rule-overflow Secondary Bar is dismissed by user/system interaction (`F2`/`A2`).
    @ObservationIgnored public var onRuleOverflowDismissed: (() -> Void)?
    @ObservationIgnored private var ruleOverflowZones: Set<Zone> = []
    @ObservationIgnored private var ruleOverflowSlot: Slot?
    @ObservationIgnored private var manualOverflowFloor: Set<Zone>?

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
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    /// The display a bar is on, by its key; a display NookBar has no key for is one slot of its own.
    private struct Slot: Hashable {
        var display: DisplayKey?
    }

    /// One display's bar while it is open (R5 of slice 10, `SPEC-001` R4).
    private struct OpenBar {
        var opening: Opening
        var anchor: BarAnchor
        var notice: ClickReason?
        var members: [BarMember] = []
        /// Root zones when opened as `.zones(...)`, allowing inline `Always Hidden` toggle and `All`/group filter switches.
        var zonesRoot: Set<Zone>?
        var alwaysHiddenExpanded = false
    }

    /// Each display's window, made when its bar first shows.
    @ObservationIgnored private var presenters: [Slot: any BarPresenting] = [:]
    /// The bars that are open, one per display at most.
    @ObservationIgnored private var bars: [Slot: OpenBar] = [:]
    /// The bar opened or shown last, which `opening`, `members` and `notice` follow.
    @ObservationIgnored private var front: Slot?
    @ObservationIgnored private var capture: Task<Void, Never>?
    @ObservationIgnored private var captureID: UInt64 = 0
    @ObservationIgnored private var pointerInMenuBar = false
    @ObservationIgnored private var panelHoveredSlots: Set<Slot> = []
    @ObservationIgnored private var panelEnteredSlots: Set<Slot> = []
    @ObservationIgnored private var hoverOpenedSlots: Set<Slot> = []
    @ObservationIgnored private var hoverDismissTasks: [Slot: Task<Void, Never>] = [:]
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
        presenter: @escaping () -> any BarPresenting,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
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
        self.sleep = sleep
        delegator.onFinished = { [weak self] result, readings in
            self?.onEvent?(.clicked(result, readings: readings))
        }
    }

    /// Takes a reading of the menu bar: a full one places the members and, with pictures on and Screen Recording
    /// granted, gives new pictures (R2).
    public func noteReading(_ reading: MenuBarReading, mainMenuBarOnScreen: Bool) {
        guard reading.placesEveryZone(mainMenuBarOnScreen: mainMenuBarOnScreen) else { return }
        lastFullReading = reading
        ensurePicturesEnabledIfGranted()
        presentAll()
        takePictures(from: reading)
    }

    /// Waits briefly for an in-flight capture started from a full reading so launch collapse does not discard its
    /// pictures prematurely (SPEC-005 R6). It comes back at `timeout` even while the capture stalls: the capture and
    /// a timer race, and the first to end resumes the caller, where a task group would wait for both (review F2).
    public func finishPendingCapture(timeout: Duration = .milliseconds(500)) async {
        guard let task = capture else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let gate = ResumeOnce(continuation)
            let timer = Task { @MainActor in
                try? await Task.sleep(for: timeout)
                gate.resume()
            }
            Task { @MainActor in
                _ = await task.value
                timer.cancel()
                gate.resume()
            }
        }
    }

    /// Opens the bar with `opening`'s members under `anchor`, or under the main display's right end without one;
    /// again while open, it shows the new opening.
    public func open(_ opening: Opening, anchor: BarAnchor?, notice: ClickReason? = nil, openedByHover: Bool = false) {
        guard let anchor = anchor ?? defaultAnchor() else { return }
        onOpen?()
        let slot = slot(of: anchor)
        hoverDismissTasks.removeValue(forKey: slot)?.cancel()
        // A bar that opens anew starts unhovered; one already open keeps what the pointer is doing over it.
        if bars[slot] == nil {
            panelHoveredSlots.remove(slot)
            panelEnteredSlots.remove(slot)
        }
        if openedByHover {
            hoverOpenedSlots.insert(slot)
        } else {
            hoverOpenedSlots.remove(slot)
        }
        let zonesRoot: Set<Zone>? =
            if case .zones(let zones) = opening {
                zones
            } else {
                nil
            }
        bars[slot] = OpenBar(opening: opening, anchor: anchor, notice: notice, zonesRoot: zonesRoot)
        front = slot
        present(slot)
        sync()
        let shown = bars[slot]?.members ?? []
        onEvent?(
            .opened(
                opening, members: shown.count, pictures: shown.count { pictures[$0.key] != nil },
                display: DisplayPosition.of(slot.display, in: displays())))
        scheduleHoverDismissIfNeeded(for: slot)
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
        for task in hoverDismissTasks.values {
            task.cancel()
        }
        hoverDismissTasks.removeAll()
        hoverOpenedSlots.removeAll()
        panelHoveredSlots.removeAll()
        panelEnteredSlots.removeAll()
        let hadRuleOverflow = !ruleOverflowZones.isEmpty
        ruleOverflowZones.removeAll()
        ruleOverflowSlot = nil
        manualOverflowFloor = nil
        if hadRuleOverflow, reason != .ruleEnded {
            onRuleOverflowDismissed?()
        }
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
        hoverDismissTasks.removeValue(forKey: slot)?.cancel()
        hoverOpenedSlots.remove(slot)
        panelHoveredSlots.remove(slot)
        panelEnteredSlots.remove(slot)
        let hadRuleOverflow = ruleOverflowSlot == slot && !ruleOverflowZones.isEmpty
        if ruleOverflowSlot == slot {
            ruleOverflowZones.removeAll()
            ruleOverflowSlot = nil
            manualOverflowFloor = nil
        }
        if hadRuleOverflow, reason != .ruleEnded {
            onRuleOverflowDismissed?()
        }
        guard bars.removeValue(forKey: slot) != nil else { return }
        presenters[slot]?.dismiss()
        if front == slot {
            front = bars.keys.first
        }
        sync()
        onEvent?(.closed(reason))
    }

    /// A click on NookBar's icon, the Show/Hide widget, or a pointer-reveal gesture (HIDE-06, R8, SPEC-006 R3/R4):
    /// with the bar open, closes it; while a zone would collapse, collapses it normally; with `alwaysShow`, opens
    /// Secondary Bar directly; otherwise projects the item frame & menusEnd onto `anchor`'s display before checking its
    /// own notch, 48 pt clear of it, and logs what it found before it opens the zones or the bar (R2, R5 of
    /// SPEC-FURL-2026-11-22-003).
    public func iconClicked(_ action: IconClick.Action, anchor: BarAnchor?, fromHover: Bool = false) async {
        // HIDE-09 (R4, R5 of slice 10): the click came from the display it anchors on, whose bar it closes when open.
        let slot = anchor.map(slot(of:)) ?? Slot(display: nil)
        if bars[slot] != nil, action != .openMenu {
            close(.iconClicked, in: slot)
            return
        }
        guard let shown = Self.zones(shownBy: action, visibility: zones.visibility) else {
            zones.click(action, from: slot.display)
            return
        }
        if alwaysShow {
            open(.zones(shown), anchor: anchor, openedByHover: fromHover)
            return
        }
        let allDisplays = displays()
        let targetDisplay =
            anchor.flatMap { anchor in
                allDisplays.first {
                    ($0.key != nil && $0.key == anchor.display.key) || $0.frame == anchor.display.frame
                } ?? anchor.display
            } ?? allDisplays.first
        let counted = takingRoom(shown)
        // R5 of SPEC-FURL-2026-11-22-003: what the room check found, or why it found nothing, goes to the log first.
        let outcome = await roomOutcome(of: counted, on: targetDisplay, displays: allDisplays)
        onEvent?(
            .roomJudged(
                zones: shown, display: DisplayPosition.of(targetDisplay?.key, in: allDisplays), outcome: outcome))
        guard case .judged(let verdict) = outcome, !verdict.fits else {
            zones.click(action, from: slot.display)
            return
        }
        onEvent?(.openedForRoom)
        open(.zones(shown), anchor: anchor, openedByHover: fromHover)
    }

    /// The room `counted`'s items have on `target`, or why it is not judged (R2, R5 of SPEC-FURL-2026-11-22-003). A
    /// verdict needs Accessibility, a full reading that places an item of those zones and, on a display without a notch,
    /// the end of the front app's menus from NookBarScanner; with no menus' end a display with a notch is judged by its
    /// notch alone.
    private func roomOutcome(of counted: Set<Zone>, on target: DisplayMetrics?, displays: [DisplayMetrics]) async
        -> RoomOutcome
    {
        guard accessibilityGranted() else { return .notJudged(.noAccessibility) }
        guard let reading = lastFullReading else { return .notJudged(.noFullReading) }
        guard let target, RoomCheck.leftmostFrame(of: counted, in: reading) != nil else { return .notJudged(.noItems) }
        var end: Double?
        if let owner = menuBarOwner() {
            end = (try? await performMenusEnd(scanner, owner)) ?? nil
        }
        guard
            let verdict = RoomCheck.verdict(zones: counted, in: reading, menusEnd: end, on: target, displays: displays)
        else {
            return .notJudged(.noMenusEnd)
        }
        return .judged(verdict)
    }

    /// The zones whose items take room when `shown` shows (R3.i of SPEC-FURL-2026-11-21-001): compact Always hidden shows
    /// the items it does not count beside Hidden's, so they count with Hidden.
    private func takingRoom(_ shown: Set<Zone>) -> Set<Zone> {
        shown.contains(.hidden) && zones.alwaysHiddenIsEmpty ? shown.union([.alwaysHidden]) : shown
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

    /// Opens Secondary Bar instead of expanding menu bar dividers when `alwaysShow` is on or `zone` would not fit
    /// beside the frontmost app's menus on the main display (`SPEC-003` R2, `HIDE-06`).
    public func openForRuleOverflow(_ zone: Zone) async -> Bool {
        let requested: Set<Zone> = zone == .alwaysHidden ? [.alwaysHidden, .hidden] : [.hidden]
        let anchor = iconAnchor()
        var overflows = alwaysShow
        if !overflows {
            let allDisplays = displays()
            let targetDisplay =
                anchor.flatMap { anchor in
                    allDisplays.first {
                        ($0.key != nil && $0.key == anchor.display.key) || $0.frame == anchor.display.frame
                    } ?? anchor.display
                } ?? allDisplays.first
            let counted = takingRoom(requested)
            if accessibilityGranted(),
                let reading = lastFullReading,
                let targetDisplay,
                RoomCheck.leftmostFrame(of: counted, in: reading) != nil,
                let owner = menuBarOwner(),
                let end = (try? await performMenusEnd(scanner, owner)) ?? nil,
                let fits = RoomCheck.fits(
                    zones: counted, in: reading, menusEnd: end, on: targetDisplay, displays: allDisplays),
                !fits
            {
                onEvent?(.openedForRoom)
                overflows = true
            }
        }
        guard overflows else { return false }
        let resolvedSlot = (anchor ?? defaultAnchor()).map(slot(of:)) ?? Slot(display: nil)
        if ruleOverflowSlot == nil, let existing = bars[resolvedSlot], case .zones(let existingZones) = existing.opening
        {
            manualOverflowFloor = existingZones
        }
        ruleOverflowZones.insert(zone)
        ruleOverflowSlot = resolvedSlot
        hoverDismissTasks.removeValue(forKey: resolvedSlot)?.cancel()
        // Preserve an already-open group view or broader zone set while tracking ruleOverflowZones (`A10`/`U7`/`F2`).
        if let existing = bars[resolvedSlot] {
            switch existing.opening {
            case .group:
                return true
            case .zones(let existingZones) where requested.isSubset(of: existingZones):
                return true
            case .zones:
                break
            }
        }
        let base: Set<Zone> =
            ruleOverflowZones.contains(.alwaysHidden) ? [.alwaysHidden, .hidden] : [.hidden]
        let shown = base.union(manualOverflowFloor ?? [])
        open(.zones(shown), anchor: anchor, openedByHover: false)
        ruleOverflowSlot = resolvedSlot
        return true
    }

    /// Closes a rule-overflow Secondary Bar once `zone`'s hold ends, unless the user switched to viewing a group (`SPEC-003` R2.b).
    public func closeRuleOverflow(_ zone: Zone) {
        guard ruleOverflowZones.remove(zone) != nil else { return }
        guard let slot = ruleOverflowSlot, let bar = bars[slot], case .zones = bar.opening else {
            if ruleOverflowZones.isEmpty {
                ruleOverflowSlot = nil
                manualOverflowFloor = nil
            }
            return
        }
        if ruleOverflowZones.isEmpty {
            let floor = manualOverflowFloor
            ruleOverflowSlot = nil
            manualOverflowFloor = nil
            if let floor, !floor.isEmpty {
                open(.zones(floor), anchor: bar.anchor, openedByHover: false)
            } else {
                close(.ruleEnded, in: slot)
            }
        } else {
            let base: Set<Zone> =
                ruleOverflowZones.contains(.alwaysHidden) ? [.alwaysHidden, .hidden] : [.hidden]
            let remaining = base.union(manualOverflowFloor ?? [])
            open(.zones(remaining), anchor: bar.anchor, openedByHover: false)
            ruleOverflowSlot = slot
        }
    }

    /// A click on a member (R3): refused at once, the bar stays with the reason; otherwise the bar closes and the click
    /// is delegated, and a click that could not be made opens the bar again with the reason.
    public func memberClicked(_ key: ItemKey, button: ClickButton) async {
        guard let slot = front ?? bars.keys.first else { return }
        await memberClicked(key, button: button, in: slot)
    }

    /// A click on a member of `slot`'s bar. Own items (`ItemGroup`, `Widget`) run internally without synthetic events (`INV1`).
    private func memberClicked(_ key: ItemKey, button: ClickButton, in slot: Slot) async {
        guard let bar = bars[slot], let member = bar.members.first(where: { $0.key == key }) else { return }
        if let (ownKind, ownID) = key.ownItem {
            switch ownKind {
            case .spacer:
                return
            case .group:
                var updated = bar
                if updated.zonesRoot == nil, case .zones(let zones) = updated.opening {
                    updated.zonesRoot = zones
                }
                updated.opening = .group(ownID)
                updated.notice = nil
                bars[slot] = updated
                front = slot
                present(slot)
                sync()
                return
            case .widget:
                guard let widget = ownItems().widgets.first(where: { $0.id == ownID }) else { return }
                let anchor = bar.anchor
                close(.memberClicked, in: slot)
                if widget.action.effective != .secondaryBar {
                    await perform(widget.action.effective, anchor: anchor)
                }
                return
            }
        }
        if let reason = delegator.refusal() {
            // Refused at once: the bar stays open with the reason, and the delegator, which would check again, does
            // not run, so that a click is never made with the bar still open.
            delegator.refuse(reason)
            hoverDismissTasks.removeValue(forKey: slot)?.cancel()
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

    public func toggleAlwaysHidden() {
        guard let slot = front ?? bars.keys.first else { return }
        toggleAlwaysHidden(in: slot)
    }

    private func toggleAlwaysHidden(in slot: Slot) {
        guard var bar = bars[slot], bar.zonesRoot == [.hidden] else { return }
        bar.alwaysHiddenExpanded.toggle()
        bar.opening = bar.alwaysHiddenExpanded ? .zones([.alwaysHidden, .hidden]) : .zones([.hidden])
        bar.notice = nil
        bars[slot] = bar
        front = slot
        present(slot)
        sync()
    }

    public func selectGroupFilter(_ groupID: UUID?) {
        guard let slot = front ?? bars.keys.first else { return }
        selectGroupFilter(groupID, in: slot)
    }

    private func selectGroupFilter(_ groupID: UUID?, in slot: Slot) {
        guard var bar = bars[slot] else { return }
        if let groupID {
            if bar.zonesRoot == nil, case .zones(let zones) = bar.opening {
                bar.zonesRoot = zones
            }
            bar.opening = .group(groupID)
        } else {
            let zones: Set<Zone> =
                bar.alwaysHiddenExpanded
                ? [.alwaysHidden, .hidden]
                : (bar.zonesRoot ?? [.hidden])
            bar.opening = .zones(zones)
        }
        bar.notice = nil
        bars[slot] = bar
        front = slot
        present(slot)
        sync()
    }

    public func refreshAppearance() {
        presentAll()
    }

    /// A group button's click or hover: its members, or closing the bar it opened.
    public func openGroup(_ id: UUID, anchor: BarAnchor?, fromHover: Bool = false) {
        // R5 of slice 10: on the display it was clicked on, the same group's button closes the bar, another's switches it.
        let slot = anchor.map(slot(of:)) ?? Slot(display: nil)
        if !fromHover, bars[slot]?.opening == .group(id) {
            close(.iconClicked, in: slot)
        } else {
            open(.group(id), anchor: anchor, openedByHover: fromHover)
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

    /// R1, R2 of SPEC-FURL-2026-11-20-003: whether the display `key` names has room for the Visible and Hidden items:
    /// the last full reading's answer, projected onto it, when Accessibility, the front app and the end of its menus are
    /// known; else whether that display has no notch. Nil when no connected display has that key.
    public func roomAnswer(on key: DisplayKey?) async -> RoomAnswer? {
        let all = displays()
        guard let key, let display = all.first(where: { $0.key == key }) else { return nil }
        // Hidden's leftmost item, or Visible's when Hidden has none (R2.d), or compact Always hidden's when it shows items
        // beside Hidden's (R3.i of SPEC-FURL-2026-11-21-001).
        let counted = takingRoom([.hidden, .visible])
        var fits: Bool?
        if accessibilityGranted(), let reading = lastFullReading,
            RoomCheck.leftmostFrame(of: counted, in: reading) != nil, let owner = menuBarOwner(),
            let end = (try? await performMenusEnd(scanner, owner)) ?? nil
        {
            fits = RoomCheck.fits(zones: counted, in: reading, menusEnd: end, on: display, displays: all)
        }
        return RoomCheck.answer(fits: fits, on: display)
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

    /// The bundles of the apps running now, as the running apps' listing kept them at its last look: no look of its own
    /// at each open, keystroke or press (SEARCH-08, SPEC-FURL-2026-11-21-005).
    public var running: Set<String> {
        apps.targetBundles
    }

    static func cellWidth(for member: BarMember, picture: ItemPicture?) -> Double {
        if member.sfSymbol != nil {
            let badgeExtra = Double((member.badgeText ?? "").count) * 7.0
            let natural = max(member.width ?? 28, 28 + badgeExtra)
            return SecondaryBarLayout.cellWidth(natural)
        }
        guard let picture, picture.pixelHeight > 0 else {
            return SecondaryBarLayout.cellWidth(member.width)
        }
        let fitted = WellChipLayout.size(
            for: picture, chipWidth: member.width, trackContentHeight: SecondaryBarLayout.rowHeight)
        return SecondaryBarLayout.cellWidth(Double(fitted.width) + 4.0)
    }

    /// Tracks pointer entry/exit in the macOS menu bar for hover auto-dismiss (SPEC-006 R3, SPEC-001 R4).
    public func notePointerInMenuBar(_ inside: Bool) {
        pointerInMenuBar = inside
        if inside {
            for slot in bars.keys {
                hoverDismissTasks.removeValue(forKey: slot)?.cancel()
            }
        } else {
            for slot in bars.keys {
                scheduleHoverDismissIfNeeded(for: slot)
            }
        }
    }

    private func notePointerInPanel(_ inside: Bool, in slot: Slot) {
        if inside {
            pointerInMenuBar = false
            panelHoveredSlots.insert(slot)
            panelEnteredSlots.insert(slot)
            hoverDismissTasks.removeValue(forKey: slot)?.cancel()
        } else {
            panelHoveredSlots.remove(slot)
            scheduleHoverDismissIfNeeded(for: slot)
        }
    }

    private func isAutoDismissEligible(for slot: Slot) -> Bool {
        guard let bar = bars[slot], bar.notice == nil, !delegator.isClicking else { return false }
        if ruleOverflowSlot == slot, !ruleOverflowZones.isEmpty {
            return false
        }
        if hoverOpenedSlots.contains(slot) {
            return true
        }
        return settings.settings.menuBar.autoCollapse && panelEnteredSlots.contains(slot)
    }

    private func scheduleHoverDismissIfNeeded(for slot: Slot) {
        guard isAutoDismissEligible(for: slot),
            !pointerInMenuBar, !panelHoveredSlots.contains(slot),
            hoverDismissTasks[slot] == nil
        else { return }
        let sleep = sleep
        hoverDismissTasks[slot] = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: Self.hoverDismissDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.hoverDismissTasks[slot] = nil
            guard self.isAutoDismissEligible(for: slot),
                !self.pointerInMenuBar, !self.panelHoveredSlots.contains(slot)
            else { return }
            self.close(.hoverExited, in: slot)
        }
    }

    /// Hands the window the members of the opening now, with their pictures, inline controls, styleLook, and notice.
    private func present(_ slot: Slot) {
        guard var bar = bars[slot] else { return }
        let currentOwn = ownItems()
        let activeRunning = running
        bar.members =
            switch bar.opening {
            case .zones(let zones):
                BarMembers.members(in: zones, reading: lastFullReading, running: activeRunning, ownItems: currentOwn)
            case .group(let id):
                currentOwn.groups.first { $0.id == id }.map {
                    BarMembers.members(of: $0, reading: lastFullReading, running: activeRunning)
                } ?? []
            }
        bars[slot] = bar
        let cells = bar.members.map { member in
            let picture = pictures[member.key]
            var localizedItemName = member.itemName
            if let (kind, id) = member.key.ownItem {
                switch kind {
                case .group:
                    let group = currentOwn.groups.first { $0.id == id }
                    let trimmed = group?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    localizedItemName = trimmed.isEmpty ? String(localized: "Group", bundle: .module) : trimmed
                case .widget:
                    if let widget = currentOwn.widgets.first(where: { $0.id == id }) {
                        localizedItemName = widget.badge.isEmpty ? widget.action.effective.title : widget.badge
                    }
                case .spacer:
                    break
                }
            }
            return BarContent.Cell(
                key: member.key, appName: member.appName, width: Self.cellWidth(for: member, picture: picture),
                picture: picture, itemName: localizedItemName, sfSymbol: member.sfSymbol, badgeText: member.badgeText)
        }
        let alwaysHiddenToggle: BarContent.AlwaysHiddenToggle? = {
            guard bar.zonesRoot == [.hidden], case .zones = bar.opening else { return nil }
            let ahCount = BarMembers.members(
                in: [.alwaysHidden], reading: lastFullReading, running: activeRunning, ownItems: currentOwn
            ).count
            guard ahCount > 0 else { return nil }
            return BarContent.AlwaysHiddenToggle(isExpanded: bar.alwaysHiddenExpanded, count: ahCount)
        }()
        let groupPills: [BarContent.GroupFilterPill] = {
            guard bar.zonesRoot != nil, !currentOwn.groups.isEmpty else { return [] }
            let isZonesOpening: Bool =
                if case .zones = bar.opening { true } else { false }
            var pills = [
                BarContent.GroupFilterPill(
                    id: nil, title: String(localized: "All", bundle: .module), symbol: nil, selected: isZonesOpening)
            ]
            for group in currentOwn.groups {
                let title = group.name.isEmpty ? String(localized: "Group", bundle: .module) : group.name
                pills.append(
                    BarContent.GroupFilterPill(
                        id: group.id, title: title, symbol: group.symbol, selected: bar.opening == .group(group.id)))
            }
            return pills
        }()
        let resolvedStyle = settings.settings.appearance.style(for: slot.display)
        let styleLook: MenuBarStyle? = resolvedStyle.fill != .none ? resolvedStyle : nil
        window(for: slot).present(
            BarContent(
                cells: cells, notice: bar.notice, alwaysHiddenToggle: alwaysHiddenToggle, groupPills: groupPills,
                styleLook: styleLook),
            anchor: bar.anchor)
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
        made.onPointerHoverChanged = { [weak self] inside in
            self?.notePointerInPanel(inside, in: slot)
        }
        made.onToggleAlwaysHidden = { [weak self] in
            self?.toggleAlwaysHidden(in: slot)
        }
        made.onSelectGroupFilter = { [weak self] groupID in
            self?.selectGroupFilter(groupID, in: slot)
        }
        presenters[slot] = made
        return made
    }

    /// The main display's right end, for an opening no status item anchors.
    private func defaultAnchor() -> BarAnchor? {
        displays().first.map(BarAnchor.rightEnd(of:))
    }

    /// Pictures of the reading's named items and positional system items, with pictures on and Screen Recording granted.
    private func takePictures(from reading: MenuBarReading) {
        // A reading with every zone shown is often followed at once by a collapse (the launch's restore, the end of a
        // run): a capture made while the zones move would show the wrong bar, so it is made only while every zone
        // still shows, and dropped when they stopped showing meanwhile (R2).
        guard itemPictures, screenRecordingGranted(), zonesShown(), let main = displays().first else { return }
        var frames: [ItemKey: ScreenRect] = [:]
        var systemFrames: [Int: ScreenRect] = [:]
        for (index, identity) in reading.identities.enumerated() {
            switch identity {
            case .stable(let key):
                frames[key] = reading.items[index].reading.frame
            case .system(let position):
                systemFrames[position] = reading.items[index].reading.frame
            case .temporary, .own:
                break
            }
        }
        guard !frames.isEmpty || !systemFrames.isEmpty else { return }
        let menuBar = ScreenRect(
            x: main.frame.minX, y: 0, width: main.frame.width,
            height: max(MenuBarGeometry.barHeight(of: main), MenuBarGeometry.leastBarHeight))
        let capturer = capturer
        let request = PictureCaptureRequest(items: frames, system: systemFrames, menuBar: menuBar)
        let keys = Set(frames.keys)
        let identities = reading.identities
        capture?.cancel()
        captureID &+= 1
        let token = captureID
        capture = Task { @MainActor [weak self] in
            let taken = await performCapture(capturer, request)
            defer {
                if self?.captureID == token {
                    self?.capture = nil
                }
            }
            guard let self, !Task.isCancelled, self.itemPictures, self.zonesShown() else { return }
            self.pictures.merge(taken.items) { _, new in new }
            self.systemPictures = taken.system
            self.systemPicturesIdentities = identities
            if self.pictures.count > Self.picturesKept {
                self.pictures = self.pictures.filter { keys.contains($0.key) }
            }
            self.onEvent?(.pictures(taken.items.count))
            self.presentAll()
        }
    }
}

/// A picture capture off the main actor, so that the caller comes back to it after the `await` (as `pause` does).
@concurrent
nonisolated func performCapture(_ capturer: any ItemPictureCapturing, _ request: PictureCaptureRequest) async
    -> PictureCaptureResult
{
    await capturer.capture(request)
}

/// Resumes a continuation once, for whichever of two tasks ends first (`finishPendingCapture`).
private final class ResumeOnce {
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ continuation: CheckedContinuation<Void, Never>) {
        self.continuation = continuation
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}
