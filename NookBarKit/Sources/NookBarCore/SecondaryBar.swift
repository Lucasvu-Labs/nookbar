import Foundation

/// How the secondary bar lays its members out (BAR-04, R1, SPEC-FURL-2026-11-17-006, R5 of SPEC-FURL-2026-11-20-003):
/// each member a cell sized for its item (`16` to `220 pt` matching Settings strips, `26 pt` tall), `spacing` apart,
/// `padding` inside the bar, in one row that scrolls when the bar may not be as wide as it.
public enum SecondaryBarLayout {
    public static let spacing = 4.0
    public static let padding = 8.0
    public static let rowHeight = 26.0
    /// A cell for an item whose width NookBar does not know.
    public static let unknownWidth = 24.0
    public static let narrowest = 16.0
    public static let widest = 220.0

    /// A member's cell width: its item's last width within `narrowest` to `widest`, or `unknownWidth` when unknown or
    /// not a number.
    public static func cellWidth(_ width: Double?) -> Double {
        guard let width, width.isFinite else { return unknownWidth }
        return min(max(width, narrowest), widest)
    }

    /// One row of cells `widths`, `spacing` apart (R5 of SPEC-FURL-2026-11-20-003): the row's width, and how much of it
    /// the bar shows within `maximumWidth` less the padding on both sides; the rest scrolls.
    public static func row(_ widths: [Double], maximumWidth: Double) -> (content: Double, visible: Double) {
        let content = widths.reduce(0, +) + spacing * Double(max(widths.count - 1, 0))
        return (content, max(0, min(content, maximumWidth - 2 * padding)))
    }

    /// The bar's size for cells `widths` within `maximumWidth`: the part of its one row it shows and one row's height,
    /// with the padding (R5 of SPEC-FURL-2026-11-20-003).
    public static func size(_ widths: [Double], maximumWidth: Double) -> (width: Double, height: Double) {
        guard !widths.isEmpty else { return (2 * padding, 2 * padding) }
        return (row(widths, maximumWidth: maximumWidth).visible + 2 * padding, rowHeight + 2 * padding)
    }
}

extension MenuBarGeometry {
    /// The secondary bar's frame on `display` (BAR-10, BAR-17, R1), in AppKit's screen points: `width` by `height`, its
    /// top `panelGap` under the menu bar, its right edge under `anchorMaxX` (the right edge of the status item that opened
    /// it), moved and narrowed as little as needed to stay `panelMargin` inside the display.
    public static func secondaryBarFrame(width: Double, height: Double, anchorMaxX: Double, on display: DisplayMetrics)
        -> ScreenRect
    {
        let top = secondaryBarTop(on: display)
        return place(
            ScreenRect(x: anchorMaxX - width, y: top - height, width: width, height: height), in: display.frame)
    }
}

/// One item the secondary bar shows (R1, R2, R6): another app's item named by a stable key, the zone the last full
/// reading found it in, and its width there.
public struct BarMember: Equatable, Sendable, Identifiable {
    public var key: ItemKey
    /// For the bar's help text only: never logged or copied.
    public var appName: String
    public var zone: Zone
    /// The item's width in the last full reading, nil when unknown.
    public var width: Double?
    /// For multi-item tooltips only (`App – Item`), nil when the item has no separate name.
    public var itemName: String?

    public var id: ItemKey { key }
    public var sfSymbol: String?
    public var badgeText: String?

    public var displayTitle: String {
        if let itemName, !itemName.isEmpty, itemName != appName {
            return "\(appName) – \(itemName)"
        }
        return appName
    }

    public init(
        key: ItemKey, appName: String, zone: Zone, width: Double? = nil, itemName: String? = nil,
        sfSymbol: String? = nil, badgeText: String? = nil
    ) {
        self.key = key
        self.appName = appName
        self.zone = zone
        self.width = width
        self.itemName = itemName
        self.sfSymbol = sfSymbol
        self.badgeText = badgeText
    }
}

/// Which items the secondary bar lists (Q2, R6): items with a stable key, in the zones the last full reading found them
/// in, whose app runs, left to right as read. System items and items known only by position are left out (Q4).
public enum BarMembers {
    /// The members a click or a widget that would show `zones` lists (R8, R10).
    public static func members(
        in zones: Set<Zone>, reading: MenuBarReading?, running: Set<String>, ownItems: OwnItems? = nil
    ) -> [BarMember] {
        guard let reading else { return [] }
        let identities = reading.identities
        guard let alwaysHidden = identities.firstIndex(of: .own(ControlItem.alwaysHiddenDivider.identifier)),
            let hidden = identities.firstIndex(of: .own(ControlItem.hiddenDivider.identifier)),
            alwaysHidden < hidden
        else { return [] }
        return identities.indices.compactMap { index in
            let zone: Zone = index < alwaysHidden ? .alwaysHidden : index < hidden ? .hidden : .visible
            guard zones.contains(zone) else { return nil }
            if case .own(let identifier) = identities[index] {
                guard let ownItems, let (kind, id) = OwnItemKind.parse(identifier: identifier) else { return nil }
                let width = max(reading.items[index].reading.frame.width, 28)
                switch kind {
                case .spacer:
                    return nil
                case .group:
                    guard let group = ownItems.groups.first(where: { $0.id == id }) else { return nil }
                    let presentCount = members(of: group, reading: reading, running: running).count
                    return BarMember(
                        key: .ownItem(.group, id: id), appName: group.name.isEmpty ? "Group" : group.name,
                        zone: zone, width: width, sfSymbol: group.symbol,
                        badgeText: group.buttonTitle(present: presentCount))
                case .widget:
                    guard let widget = ownItems.widgets.first(where: { $0.id == id && $0.isEnabled }) else {
                        return nil
                    }
                    return BarMember(
                        key: .ownItem(.widget, id: id), appName: "NookBar", zone: zone, width: width,
                        itemName: widget.badge.isEmpty ? nil : widget.badge, sfSymbol: widget.drawnSymbol,
                        badgeText: widget.badge)
                }
            }
            return member(at: index, zone: zone, in: reading, running: running)
        }
    }

    /// The members of `group` present now (R6): in the last full reading, with their app running, preserving manual
    /// `group.members` order when `group.customOrder` is set.
    public static func members(of group: ItemGroup, reading: MenuBarReading?, running: Set<String>) -> [BarMember] {
        guard let reading else { return [] }
        let keys = Set(group.members.map(\.key))
        let found = placed(in: reading).compactMap { index, zone -> BarMember? in
            guard let key = reading.identities[index].stableKey, keys.contains(key) else { return nil }
            return member(at: index, zone: zone, in: reading, running: running)
        }
        guard group.customOrder else { return found }
        let byKey = Dictionary(uniqueKeysWithValues: found.map { ($0.key, $0) })
        return group.members.compactMap { byKey[$0.key] }
    }

    /// Each item of `reading` that is not NookBar's, left to right, with the zone its place against NookBar's dividers
    /// puts it in; nothing when the reading lacks a divider or has them out of order.
    public static func placed(in reading: MenuBarReading) -> [(index: Int, zone: Zone)] {
        let identities = reading.identities
        guard let alwaysHidden = identities.firstIndex(of: .own(ControlItem.alwaysHiddenDivider.identifier)),
            let hidden = identities.firstIndex(of: .own(ControlItem.hiddenDivider.identifier)),
            alwaysHidden < hidden
        else { return [] }
        return identities.indices.compactMap { index in
            if case .own = identities[index] {
                return nil
            }
            let zone: Zone = index < alwaysHidden ? .alwaysHidden : index < hidden ? .hidden : .visible
            return (index, zone)
        }
    }

    private static func member(at index: Int, zone: Zone, in reading: MenuBarReading, running: Set<String>)
        -> BarMember?
    {
        guard let key = reading.identities[index].stableKey, running.contains(key.bundleIdentifier) else { return nil }
        let item = reading.items[index]
        return BarMember(
            key: key, appName: item.appName, zone: zone, width: item.reading.frame.width, itemName: key.name)
    }
}

/// Whether the items a click would show fit between the app menus (or the notch) and the screen's right edge (HIDE-05,
/// HIDE-06, R8, R9): 8 pt right of the menus and 48 pt right of a notch (R1 of SPEC-FURL-2026-11-22-003).
public enum RoomCheck {
    /// How far right of the app menus' end the leftmost item must start. Beside a notch it takes
    /// `NotchCheck.clearance` instead.
    public static let margin = 8.0
    /// The widest main display HIDE-05 leaves alone.
    public static let wideDisplay = 2560.0

    /// The frame of the leftmost item in `zones` as `reading` placed it, system items and items known only by position
    /// included; nil when those zones hold no item or the reading lacks NookBar's dividers.
    public static func leftmostFrame(of zones: Set<Zone>, in reading: MenuBarReading) -> ScreenRect? {
        BarMembers.placed(in: reading)
            .filter { zones.contains($0.zone) }
            .map { reading.items[$0.index].reading.frame }
            .min { $0.minX < $1.minX }
    }

    /// The left edge of the leftmost item in `zones` as `reading` placed it, system items and items known only by
    /// position included; nil when those zones hold no item or the reading lacks NookBar's dividers.
    public static func leftmostX(of zones: Set<Zone>, in reading: MenuBarReading) -> Double? {
        leftmostFrame(of: zones, in: reading)?.minX
    }

    /// Projects `leftmostFrame` onto `target` from the display holding it (right-edge aligned via `NotchCheck.span`),
    /// projects `menusEnd` relative to its source display's left edge (`minX`), and checks `target`'s own notch.
    public static func fits(
        zones: Set<Zone>, in reading: MenuBarReading, menusEnd: Double, on target: DisplayMetrics,
        displays: [DisplayMetrics]
    ) -> Bool? {
        verdict(zones: zones, in: reading, menusEnd: menusEnd, on: target, displays: displays)?.fits
    }

    /// Where the leftmost item in `zones` starts on `target`, placed at the same distance from its right edge as `reading`
    /// found it (`NotchCheck.span`), and where it needs to start, as `fits(leftmostX:menusEnd:notch:)` puts it with
    /// `menusEnd` projected from its own display's left edge. With no `menusEnd`, a display with a notch is judged by
    /// the notch alone (R2, R5 of SPEC-FURL-2026-11-22-003). Nil when the zones hold no item, the reading lacks
    /// NookBar's dividers, or neither the menus' end nor a notch is known.
    public static func verdict(
        zones: Set<Zone>, in reading: MenuBarReading, menusEnd: Double?, on target: DisplayMetrics,
        displays: [DisplayMetrics]
    ) -> RoomVerdict? {
        guard let frame = leftmostFrame(of: zones, in: reading) else { return nil }
        let holder = MenuBarGeometry.display(holding: frame, in: displays) ?? displays.first
        let projectedLeftmost = holder.map { NotchCheck.span(of: frame, from: $0, on: target).lowerBound } ?? frame.minX
        let projectedMenusEnd = menusEnd.map { end in
            let source = displays.first { end >= $0.frame.minX && end <= $0.frame.maxX } ?? displays.first
            guard let source, source.frame != target.frame else { return end }
            return target.frame.minX + (end - source.frame.minX)
        }
        guard let needed = neededX(menusEnd: projectedMenusEnd, notch: MenuBarGeometry.notchSpan(of: target)) else {
            return nil
        }
        return RoomVerdict(leftmostX: projectedLeftmost, neededX: needed, notchOnly: projectedMenusEnd == nil)
    }

    /// Whether everything from `leftmostX` rightwards fits: `margin` right of `menusEnd` and, beside a notch,
    /// `NotchCheck.clearance` right of its right edge (R1 of SPEC-FURL-2026-11-22-003).
    public static func fits(leftmostX: Double, menusEnd: Double, notch: ClosedRange<Double>? = nil) -> Bool {
        neededX(menusEnd: menusEnd, notch: notch).map { leftmostX >= $0 } ?? true
    }

    /// Where the leftmost item must start: `margin` right of `menusEnd` when it is known, and `NotchCheck.clearance` right
    /// of a notch; nil with neither.
    static func neededX(menusEnd: Double?, notch: ClosedRange<Double>?) -> Double? {
        let rightOfMenus = menusEnd.map { $0 + margin }
        // ADR-FURL-2026-11-25-002: the 48 pt beside a notch hold MenuBarAgent's » and Switchboard's wings.
        let rightOfNotch = notch.map { $0.upperBound + NotchCheck.clearance }
        return [rightOfMenus, rightOfNotch].compactMap { $0 }.max()
    }

    /// HIDE-05 (R9): auto-collapse leaves Hidden shown on a main display wider than `wideDisplay` where Visible and
    /// Hidden fit.
    public static func keepsHiddenShown(mainDisplayWidth: Double, hiddenFits: Bool) -> Bool {
        mainDisplayWidth > wideDisplay && hiddenFits
    }

    /// R2 of SPEC-FURL-2026-11-20-003: whether `display` has room for the Visible and Hidden items. `fits`, the answer of
    /// a full reading, decides when there is one; without it, a display without a notch has room and one with a notch
    /// has none.
    public static func answer(fits: Bool?, on display: DisplayMetrics) -> RoomAnswer {
        if let fits {
            return RoomAnswer(hasRoom: fits, basis: .reading)
        }
        let notched = MenuBarGeometry.notchSpan(of: display) != nil
        return RoomAnswer(hasRoom: !notched, basis: notched ? .notch : .noNotch)
    }
}

/// Whether a display has room for the Visible and Hidden items, and what the answer rests on (R2, R7 of
/// SPEC-FURL-2026-11-20-003).
public struct RoomAnswer: Equatable, Sendable {
    public enum Basis: String, Equatable, Sendable {
        case reading
        case noNotch = "no notch, no reading"
        case notch = "notch, no reading"
    }

    public var hasRoom: Bool
    public var basis: Basis

    public init(hasRoom: Bool, basis: Basis) {
        self.hasRoom = hasRoom
        self.basis = basis
    }
}

/// What the room check found for the zones a click would show (R2, R5 of SPEC-FURL-2026-11-22-003): where their leftmost
/// item starts on the click's display, where it needs to start, and whether the notch alone decided it, as the front
/// app's menus' end was unknown.
public struct RoomVerdict: Equatable, Sendable {
    public var leftmostX: Double
    public var neededX: Double
    public var notchOnly: Bool

    public init(leftmostX: Double, neededX: Double, notchOnly: Bool) {
        self.leftmostX = leftmostX
        self.neededX = neededX
        self.notchOnly = notchOnly
    }

    /// Whether the items fit.
    public var fits: Bool { leftmostX >= neededX }
}

/// The room a click found before it opens the zones or the secondary bar (R5 of SPEC-FURL-2026-11-22-003): a verdict, or
/// why there is none.
public enum RoomOutcome: Equatable, Sendable {
    case judged(RoomVerdict)
    case notJudged(Unjudged)

    /// Why a click's room was not judged, in the words the log uses.
    public enum Unjudged: String, Equatable, Sendable {
        case noAccessibility = "no accessibility"
        case noFullReading = "no full reading"
        case noItems = "no items"
        case noMenusEnd = "no menus end"
    }
}

/// The mouse button a delegated click posts (BAR-03, R3).
public enum ClickButton: String, CaseIterable, Sendable {
    case left
    case right
}

/// Where a delegated click goes (BAR-03, R3), in the coordinates of events and Accessibility.
public enum DelegatedClick {
    /// Why a reading taken after the lease gives no place to click.
    public enum Miss: String, Error, Sendable {
        case notInReading = "not-in-reading"
        case offMenuBar = "off-menu-bar"
        case underMenus = "under-menus"
        case underNotch = "under-notch"
    }

    /// Where a click on an item goes: the centre of its frame, and the display whose menu bar holds it.
    public struct Place: Equatable, Sendable {
        public var point: ScreenPoint
        public var display: DisplayMetrics

        public init(point: ScreenPoint, display: DisplayMetrics) {
            self.point = point
            self.display = display
        }
    }

    /// The centre of `key`'s frame in `reading`, as `place(of:in:displays:menusEnd:)` finds it.
    public static func target(
        of key: ItemKey, in reading: MenuBarReading, displays: [DisplayMetrics], menusEnd: Double?
    )
        -> Result<ScreenPoint, Miss>
    {
        place(of: key, in: reading, displays: displays, menusEnd: menusEnd).map(\.point)
    }

    /// The centre of `key`'s frame in `reading` and the display whose menu bar holds it, when the item has a frame with
    /// area whose centre is on the menu bar of one of `displays`, whose left edge is right of the front app's menus there,
    /// and which does not overlap that display's notch (R1 of SPEC-FURL-2026-11-19-004, ADR-FURL-2026-11-19-002) or the
    /// `NotchCheck.clearance` on either side of it (R3 of SPEC-FURL-2026-11-22-003).
    /// `menusEnd` is a global x with no display: the first display compares it as read, as it always did; another
    /// display compares it when it lies on that display, and otherwise takes its notch's right edge as the menus' end,
    /// or, with no notch, the item as under the menus.
    public static func place(
        of key: ItemKey, in reading: MenuBarReading, displays: [DisplayMetrics], menusEnd: Double?
    ) -> Result<Place, Miss> {
        guard let index = reading.identities.firstIndex(of: .stable(key)) else { return .failure(.notInReading) }
        let frame = reading.items[index].reading.frame
        guard let first = displays.first, frame.isFinite, frame.width > 0, frame.height > 0 else {
            return .failure(.offMenuBar)
        }
        let centre = ScreenPoint(x: frame.midX, y: frame.midY)
        guard let holder = MenuBarGeometry.display(holding: frame, in: displays),
            MenuBarGeometry.menuBarContains(quartz: centre, displays: displays)
        else { return .failure(.offMenuBar) }
        let notch = MenuBarGeometry.notchSpan(of: holder)
        if holder.frame == first.frame {
            if let menusEnd, frame.minX < menusEnd {
                return .failure(.underMenus)
            }
        } else if let menusEnd, menusEnd >= holder.frame.minX, menusEnd <= holder.frame.maxX {
            if frame.minX < menusEnd {
                return .failure(.underMenus)
            }
        } else if let notch {
            // Q2 of SPEC-FURL-2026-11-19-004: an app's menus end left of the notch on a notched display (probe P4).
            if frame.minX < notch.upperBound {
                return .failure(.underMenus)
            }
        } else {
            return .failure(.underMenus)
        }
        // ADR-FURL-2026-11-25-002: Switchboard's wings and MenuBarAgent's » take up to 48 pt beside a notch, so a click
        // there could land on them.
        if let notch, frame.minX < notch.upperBound + NotchCheck.clearance,
            frame.maxX > notch.lowerBound - NotchCheck.clearance
        {
            return .failure(.underNotch)
        }
        return .success(Place(point: centre, display: holder))
    }
}

extension DelegatedClick {
    /// What one reading after the lease found for the clicked item, for the log (R3 of SPEC-FURL-2026-11-19-004): the
    /// outcome's case name, the place of the display that holds the item and the x of its frame, in numbers only.
    public struct ReadingNote: Equatable, Sendable {
        public var outcome: String
        public var display: DisplayPosition?
        public var x: Double?

        public init(outcome: String, display: DisplayPosition? = nil, x: Double? = nil) {
            self.outcome = outcome
            self.display = display
            self.x = x
        }

        public var logLine: String {
            "Delegated click reading: \(outcome)" + (display.map { " on " + $0.text } ?? "")
                + (x.map { " at x \(Int($0))" } ?? "")
        }
    }
}

/// Watching the window list for the menu a delegated click opened (BAR-13, R4): NookBar reads it every `interval`,
/// waits up to `waitForMenu` for a window at the pop-up menu level, then while one shows, up to `waitWhileOpen` more,
/// and takes the menu as closed after `closedReads` reads in a row without one.
public struct MenuWatch: Equatable, Sendable {
    public static let interval: Duration = .milliseconds(200)
    public static let waitForMenu: Duration = .seconds(8)
    public static let waitWhileOpen: Duration = .seconds(60)
    public static let closedReads = 2

    public enum Ending: String, Sendable {
        case menuClosed = "menu-closed"
        case noMenu = "no-menu"
        case timeLimit = "time-limit"
        /// The user collapsed the zones, which ended the lease (R4.d).
        case zonesCollapsed = "zones-collapsed"
        /// NookBar quit, or stopped the click.
        case stopped
    }

    public enum Step: Equatable, Sendable {
        case wait
        case end(Ending)
    }

    private var menuSeenAt: Duration?
    private var closedStreak = 0

    public init() {}

    /// One read of the window list, `elapsed` after the click.
    public mutating func read(menuOpen: Bool, elapsed: Duration) -> Step {
        if menuOpen {
            closedStreak = 0
            let seen = menuSeenAt ?? elapsed
            menuSeenAt = seen
            return elapsed - seen >= Self.waitWhileOpen ? .end(.timeLimit) : .wait
        }
        guard let seen = menuSeenAt else {
            return elapsed >= Self.waitForMenu ? .end(.noMenu) : .wait
        }
        closedStreak += 1
        if closedStreak >= Self.closedReads {
            return .end(.menuClosed)
        }
        return elapsed - seen >= Self.waitWhileOpen ? .end(.timeLimit) : .wait
    }
}

/// Why a delegated click posted nothing (R3).
public enum ClickReason: Equatable, Sendable {
    case noAccessibility
    /// macOS does not let NookBar post events while Accessibility is allowed.
    case cannotPost
    /// A Debug or measure copy that records its events (INV5).
    case recording
    /// NookBar's items are not placed or in order.
    case zonesProblem
    /// NookBar is moving items itself, so a click would race its drags.
    case arranging
    case blocked(DragBlock)
    /// The item did not come into view on the menu bar in time.
    case noRoom
    /// The last reading that worked holds no such item: macOS gave it no room on the bar, so nothing could be clicked
    /// or pressed; `otherDisplay` says another display's bar may show it (R2 of SPEC-FURL-2026-11-19-004).
    case notShown(otherDisplay: Bool, notch: Bool = false)
    case mouseInUse
    /// Quitting, a Space change or an error stopped it.
    case interrupted

    /// The reason in case names, for the log and Copy Diagnostics.
    public var logName: String {
        switch self {
        case .noAccessibility: "no-accessibility"
        case .cannotPost: "cannot-post"
        case .recording: "recording"
        case .zonesProblem: "zones-problem"
        case .arranging: "arranging"
        case .blocked(let block): "blocked-\(block.rawValue)"
        case .noRoom: "no-room"
        case .notShown: "not-shown"
        case .mouseInUse: "mouse-in-use"
        case .interrupted: "interrupted"
        }
    }
}

/// What a delegated click came to (R3, R4).
public enum ClickResult: Equatable, Sendable {
    /// The click was posted, and the lease ended for `ending`.
    case clicked(MenuWatch.Ending)
    /// Nothing was posted and no zone was shown.
    case refused(ClickReason)
    /// The zone was leased, nothing was posted, and the lease ended.
    case failed(ClickReason)

    public var logName: String {
        switch self {
        case .clicked(let ending): "clicked \(ending.rawValue)"
        case .refused(let reason): "refused \(reason.logName)"
        case .failed(let reason): "failed \(reason.logName)"
        }
    }
}

/// Copy Diagnostics' line for the secondary bar (R7, DIAG-01): numbers and case names only.
public struct SecondaryBarDiagnostics: Equatable, Sendable {
    public var pictures: Bool
    public var spacers: Int
    public var groups: Int
    public var members: Int
    public var widgets: Int
    public var lastClick: ClickResult?

    public init(
        pictures: Bool = false, spacers: Int = 0, groups: Int = 0, members: Int = 0, widgets: Int = 0,
        lastClick: ClickResult? = nil
    ) {
        self.pictures = pictures
        self.spacers = spacers
        self.groups = groups
        self.members = members
        self.widgets = widgets
        self.lastClick = lastClick
    }

    public var line: String {
        "Secondary bar: pictures \(pictures ? "on" : "off"), \(spacers) spacers, \(groups) groups with \(members) members, "
            + "\(widgets) widgets, last click \(lastClick?.logName ?? "none")"
    }
}

/// Where a picture of an item lies in a capture of the menu bar (BAR-02, R2): its frame, in the coordinates of events,
/// taken relative to the captured `menuBar` and scaled to the capture's pixels, rounded outwards.
public struct PixelRect: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// The pixels of `frame` in a capture of `menuBar` made at `scale` pixels per point; nil when the frame has no area
    /// inside it.
    public static func crop(_ frame: ScreenRect, in menuBar: ScreenRect, scale: Double) -> PixelRect? {
        guard frame.isFinite, menuBar.isFinite, scale.isFinite, scale > 0 else { return nil }
        let minX = max(frame.minX, menuBar.minX)
        let maxX = min(frame.maxX, menuBar.maxX)
        let minY = max(frame.minY, menuBar.minY)
        let maxY = min(frame.maxY, menuBar.maxY)
        guard maxX > minX, maxY > minY else { return nil }
        let left = ((minX - menuBar.minX) * scale).rounded(.down)
        let right = ((maxX - menuBar.minX) * scale).rounded(.up)
        let top = ((minY - menuBar.minY) * scale).rounded(.down)
        let bottom = ((maxY - menuBar.minY) * scale).rounded(.up)
        return PixelRect(x: Int(left), y: Int(top), width: Int(right - left), height: Int(bottom - top))
    }
}

extension MenuBarReading {
    /// Whether the reading places every zone's items (R2, R6, R8, Q2): every zone shown when it began and when it came
    /// back, NookBar's dividers found in order, and the main display's menu bar on screen. Unlike a full reading for the
    /// saved layout, an item known only by position or an app that did not answer does not spoil it: the bar lists only
    /// stable keys, and a click reads the bar again first.
    public func placesEveryZone(mainMenuBarOnScreen: Bool) -> Bool {
        zonesShown && mainMenuBarOnScreen && !BarMembers.placed(in: self).isEmpty
    }
}

/// Minimal snapshot of an on-screen window passed to `MenuBarWindowsFilter` without importing AppKit or CG.
public struct WindowSnapshot: Equatable, Sendable {
    public var ownerPID: Int32
    public var layer: Int
    public var alpha: Double
    public var bounds: ScreenRect

    public init(ownerPID: Int32, layer: Int, alpha: Double, bounds: ScreenRect) {
        self.ownerPID = ownerPID
        self.layer = layer
        self.alpha = alpha
        self.bounds = bounds
    }
}

/// Detects open menus and menu-bar-attached third-party popovers while ignoring NookBar's own panels and normal
/// windows (SPEC-005 R7).
public enum MenuBarWindowsFilter {
    public static func isOpenMenu(
        _ windows: [WindowSnapshot], ownPID: Int32, displays: [DisplayMetrics], normalLevel: Int, popUpLevel: Int
    ) -> Bool {
        let mainMaxY = displays.first?.frame.maxY
        return windows.contains { window in
            guard window.ownerPID != ownPID, window.alpha > 0, window.bounds.isFinite,
                window.bounds.width > 0, window.bounds.height > 0
            else { return false }
            if window.layer == popUpLevel {
                return true
            }
            guard window.layer > normalLevel, let mainMaxY else { return false }
            return displays.contains { display in
                guard window.bounds.maxX > display.frame.minX, window.bounds.minX < display.frame.maxX else {
                    return false
                }
                let barHeight = max(MenuBarGeometry.barHeight(of: display), MenuBarGeometry.leastBarHeight)
                let barBottom = (mainMaxY - display.frame.maxY) + barHeight
                return window.bounds.minY >= barBottom - 6 && window.bounds.minY <= barBottom + 24
                    && window.bounds.height < 0.92 * display.frame.height
            }
        }
    }
}
