import Foundation
import NookBarCore
import Observation

/// What `ZonesController` tells the log (R1, R3, R8, R9), in case names and numbers only.
public enum ZoneEvent: Equatable, Sendable {
    /// NookBar's items once placed, with their x left to right.
    case placed([ControlItem], xs: [Double])
    /// AppKit had not placed an item 1 s after it was made.
    case placingTimedOut(ControlItem)
    /// The zones changed for `cause`, with `lengths` the collapsed pair and `width` the width of the display NookBar's
    /// windows are on; `display` is the place of the display that triggered it, when known (R7), and `windows` the place
    /// of the display NookBar's windows are on, when known (R4 of SPEC-FURL-2026-11-19-003).
    case changed(
        ZoneVisibility, cause: ZonesController.Cause, lengths: CollapsedPair, width: Double,
        display: DisplayPosition? = nil, windows: DisplayPosition? = nil)
    /// After a collapse: whether the right item of the hidden pair sits against the icon at `length`, and whether its
    /// left item, with everything on its left, is out of view. `setAside` is the hidden pair's long item that a narrower
    /// display's bar keeps at its old place, left out of both (R2 of SPEC-FURL-2026-11-20-001).
    case collapsed(rightAgainstIcon: Bool, leftOutOfView: Bool, length: Double, setAside: ControlItem? = nil)
    /// macOS dropped `item`; the next length, or nil when the lowerings ran out.
    case dropped(ControlItem, next: Double?)
    /// The Hidden zone's filler took `length` for an icon whose window starts `iconX` points from its display's left
    /// edge (R2 of SPEC-FURL-2026-11-24-004).
    case fillerSet(length: Double, iconX: Double)
    /// macOS dropped the filler, so it stays at 0 pt until NookBar starts again (R4.c).
    case fillerOff
    /// AppKit kept its outer margin on a trimmed item, so margin trimming is off for the session (`SPEC-FURL-2026-11-24-005` R1.c).
    case marginTrimOff
    case problem(ZonesController.Problem)
    /// Just before every zone shows for the order: the check that first read NookBar's items out of order, the width of
    /// the display their windows are on and the width their lengths were set for, each when known (R6 of
    /// SPEC-FURL-2026-11-19-005).
    case judged(since: ZonesController.OrderCheck, windowsWidth: Double?, appliedWidth: Double?)
    /// NookBar's items as AppKit showed them when NookBar found them out of order.
    case seen([ControlItem: ControlFrame])
    /// The icon has no room (true), with its window's x and the width of the display that window is on, so that a check
    /// can tell which display's menu bar lacks the room (R4 of SPEC-FURL-2026-11-13-004); or it has room again (false).
    case iconWithoutRoom(Bool, x: Double? = nil, displayWidth: Double? = nil)
    case keptShownAfterUncleanSession
    case restored(ZoneVisibility)
    /// The room on the display NookBar's windows are on changed whether Hidden is held shown: `hold` true when it is, with
    /// that display's place when known and what the answer rests on (R7 of SPEC-FURL-2026-11-20-003).
    case room(hold: Bool, display: DisplayPosition?, basis: RoomAnswer.Basis)

    /// Whether this event reflects a zone visibility change that should settle `StyleController` (SPEC-005 R9).
    public var shouldSettleStyle: Bool {
        if case .changed = self { true } else { false }
    }

    /// The event for the log (DIAG-03): case names and numbers only, never a name, a title or a bundle.
    public var logLine: String {
        func zones(_ visibility: ZoneVisibility) -> String {
            "hidden \(visibility.isShown(.hidden) ? "shown" : "collapsed"), always hidden "
                + (visibility.isShown(.alwaysHidden) ? "shown" : "collapsed")
        }
        switch self {
        case .placed(let order, let xs):
            let places = zip(order, xs).map { "\($0.rawValue) at \(Int($1))" }
            return "Placed NookBar's \(order.count) items: " + places.joined(separator: ", ")
        case .placingTimedOut(let control):
            return "AppKit had not placed NookBar's \(control.rawValue) 1 s after it was made"
        case .fillerSet(let length, let iconX):
            return HiddenFiller.logLine(length: length, iconX: iconX)
        case .fillerOff:
            return "Filler: off after a drop"
        case .marginTrimOff:
            return "Margin trim: off (window kept its margin)"
        case .changed(let visibility, let cause, let lengths, let width, let display, let windows):
            return "Zones: \(zones(visibility)) (\(cause.rawValue))\(display.map { " from " + $0.text } ?? ""); "
                + lengths.logText(windowsWidth: width) + (windows.map { "; items on " + $0.text } ?? "")
        case .collapsed(_, let outOfView, let length, let setAside?):
            return
                "Collapsed: the hidden pair's \(setAside.rawValue) is set aside on a display narrower than the widest; "
                + "its other item (\(Int(length)) pt) is \(outOfView ? "out of view" : "still drawn")"
        case .collapsed(let againstIcon, let outOfView, let length, nil):
            return "Collapsed: the hidden pair's right item is \(againstIcon ? "" : "not ")against the icon at "
                + "\(Int(length)) pt; its left item is \(outOfView ? "out of view" : "still drawn")"
        case .dropped(let control, let next?):
            return "macOS dropped NookBar's \(control.rawValue); collapsing with \(Int(next)) pt from now"
        case .dropped(let control, nil):
            return "macOS dropped NookBar's \(control.rawValue) after every lowering; every zone is shown"
        case .problem(.outOfOrder):
            return "Every zone is shown: NookBar's items are out of order"
        case .problem(.missing(let control)):
            return "Every zone is shown: NookBar's \(control.rawValue) is turned off"
        case .problem(.lengthsExhausted):
            return "Every zone is shown: macOS keeps dropping the dividers on this display"
        case .problem(.notPlaced):
            return "Every zone is shown: AppKit has not placed all of NookBar's items"
        case .judged(let site, let windowsWidth, let appliedWidth):
            let widths = [
                windowsWidth.map { "windows on a \(Int($0)) pt display" },
                appliedWidth.map { "lengths for \(Int($0)) pt" },
            ].compactMap { $0 }
            return "Out of order since the \(site.rawValue)"
                + (widths.isEmpty ? "" : ": " + widths.joined(separator: "; "))
        case .seen(let frames):
            let items = ControlItem.allCases.map { control -> String in
                guard let seen = frames[control] else { return "\(control.rawValue) not made" }
                guard seen.visible else { return "\(control.rawValue) turned off" }
                return "\(control.rawValue) at \(Int(seen.frame.minX)), \(Int(seen.frame.width)) pt, "
                    + (seen.drawn ? "drawn" : "not drawn")
            }
            return "AppKit shows NookBar's items: " + items.joined(separator: "; ")
        case .iconWithoutRoom(true, let x, let displayWidth):
            let line = "The menu bar has no room for NookBar's icon"
            guard let x else { return line }
            return line + ": its window is at x \(Int(x)) on "
                + (displayWidth.map { "a \(Int($0)) pt display" } ?? "no display")
        case .iconWithoutRoom(false, _, _):
            return "NookBar's icon has room again"
        case .keptShownAfterUncleanSession:
            return "Kept every zone shown: the previous session ended abnormally; the layout is marked unsettled"
        case .restored(let visibility):
            return "Restored the zones as saved: \(zones(visibility))"
        case .room(let hold, let display, let basis):
            return "Room: \(display?.text ?? "the display in use") has \(hold ? "room" : "no room")"
                + " for Visible and Hidden (\(basis.rawValue))"
        }
    }
}

/// NookBar's zones in the menu bar (HIDE-02, HIDE-04, HIDE-17, HIDE-23, HIDE-31): it makes the dividers, the extensions
/// and the Hidden zone's filler one after another, sets their lengths for the zones that show, checks its own items
/// through AppKit, lowers the length when macOS drops an item, stops hiding when its items are out of order, and keeps
/// what Settings › Menu Bar shows. It needs no permission and reads nothing of another app.
@Observable
public final class ZonesController {
    public enum Problem: Equatable, Sendable {
        case outOfOrder
        case missing(ControlItem)
        /// macOS kept dropping the items after every lowering on this width of main display.
        case lengthsExhausted
        /// An item AppKit had not placed 1 s after it was made, or that a check finds unplaced again.
        case notPlaced
    }

    /// The check that read NookBar's items out of order first, before a second look found the same (R6 of
    /// SPEC-FURL-2026-11-19-005).
    public enum OrderCheck: String, Sendable {
        case collapse = "collapse check"
        case afterChange = "check after a change"
        case itemMove = "item move"
    }

    public enum Cause: String, Sendable {
        case click
        case settings
        case autoCollapse = "auto-collapse"
        case restore
        case safety
        /// NookBar shows every zone while it arranges items, and goes back after (R1, D9).
        case arranging
        /// A delegated click shows its item's zone until the item's menu closes (slice 6, R3, R4, D7).
        case lease
        /// A display change brought NookBar's icon to a display whose record is applied (HIDE-09, R4 of slice 10).
        case display
        /// NookBar's windows moved to a display of another width with no change of the zones: the same zones get that
        /// width's lengths (R1 of SPEC-FURL-2026-11-19-003).
        case relength
        /// NookBar's items are right again after it showed every zone for them: the zones go back to the user's choice
        /// (R3 of SPEC-FURL-2026-11-19-003).
        case recovered
        /// The display NookBar's windows are on has room for every Visible and Hidden item, or has none: Hidden is held
        /// shown there, or the zones go back to the user's choice (R1 of SPEC-FURL-2026-11-20-003).
        case room
    }

    public private(set) var visibility = ZoneVisibility.atLaunch
    public private(set) var problem: Problem?
    /// The session before this launch ended abnormally, and the user has not collapsed a zone since (HIDE-17).
    public private(set) var uncleanStart: Bool
    public private(set) var iconWithoutRoom = false
    public private(set) var hiddenMayShow = false
    /// Whether every item has been made and placed.
    public private(set) var isPlaced = false
    /// What NookBar remembers of each display (HIDE-09, R3 of slice 10): in memory while NookBar runs, written with
    /// `saveState()`, and at once when the user sets a display's auto-collapse choice.
    public private(set) var displayRecords: DisplayRecords

    /// Whether every zone shows and none is changing, so that a reading of the bar holds every item (HIDE-31).
    public var everyZoneShown: Bool {
        visibility == .allShown && !isChanging
    }

    /// What Settings › Menu Bar says about the zones, in the order it says it (R12).
    public enum Notice: Equatable, Sendable {
        case uncleanStart
        case problem(Problem)
        case iconWithoutRoom
        case hiddenMayShow
    }

    /// The notices that apply now.
    public var notices: [Notice] {
        var notices: [Notice] = []
        if uncleanStart {
            notices.append(.uncleanStart)
        }
        if let problem {
            notices.append(.problem(problem))
        }
        if iconWithoutRoom {
            notices.append(.iconWithoutRoom)
        }
        if hiddenMayShow {
            notices.append(.hiddenMayShow)
        }
        return notices
    }

    // The hiding settings live in `settings.json` alone; these read and write it, and tell observers.

    /// The icon's style (R10); the status item draws it.
    public var iconStyle: IconStyle {
        get {
            access(keyPath: \.iconStyle)
            return store.settings.menuBar.iconStyle
        }
        set {
            guard newValue != store.settings.menuBar.iconStyle else { return }
            withMutation(keyPath: \.iconStyle) {
                updateSettings { $0.menuBar.iconStyle = newValue }
            }
            onIconStyleChange?(newValue)
        }
    }

    /// Whether a shown zone's divider draws its line (R4).
    public var dividerLines: Bool {
        get {
            access(keyPath: \.dividerLines)
            return store.settings.menuBar.dividerLines
        }
        set {
            guard newValue != store.settings.menuBar.dividerLines || store.settings.menuBar.dividerLinesChosen != true
            else { return }
            let changed = newValue != store.settings.menuBar.dividerLines
            withMutation(keyPath: \.dividerLines) {
                updateSettings {
                    $0.menuBar.dividerLines = newValue
                    $0.menuBar.dividerLinesChosen = true
                }
            }
            if changed {
                settingsChanged()
            }
        }
    }

    /// The gap beside a shown zone's divider (R1, R5 of SPEC-FURL-2026-11-19-002).
    public var dividerGap: DividerGap {
        get {
            access(keyPath: \.dividerGap)
            return store.settings.menuBar.dividerGap
        }
        set {
            guard newValue != store.settings.menuBar.dividerGap else { return }
            withMutation(keyPath: \.dividerGap) {
                updateSettings { $0.menuBar.dividerGap = newValue }
            }
            settingsChanged()
        }
    }

    /// Whether a zone the user opened collapses on its own (R6).
    public var autoCollapse: Bool {
        get {
            access(keyPath: \.autoCollapse)
            return store.settings.menuBar.autoCollapse
        }
        set {
            guard newValue != store.settings.menuBar.autoCollapse else { return }
            withMutation(keyPath: \.autoCollapse) {
                updateSettings { $0.menuBar.autoCollapse = newValue }
            }
            settingsChanged()
        }
    }

    /// Seconds, kept within `AutoCollapse.delays`.
    public var autoCollapseDelay: Int {
        get {
            access(keyPath: \.autoCollapseDelay)
            return store.settings.menuBar.autoCollapseDelay
        }
        set {
            let delay = AutoCollapse.clamped(newValue)
            guard delay != store.settings.menuBar.autoCollapseDelay else { return }
            withMutation(keyPath: \.autoCollapseDelay) {
                updateSettings { $0.menuBar.autoCollapseDelay = delay }
            }
        }
    }

    /// Hidden stays shown on the display NookBar's windows are on while it has room for every Visible and Hidden item
    /// (HIDE-05, R1, R3 and R6 of SPEC-FURL-2026-11-20-003), in `settings.json`.
    public var showsHiddenWithRoom: Bool {
        get {
            access(keyPath: \.showsHiddenWithRoom)
            return store.settings.menuBar.showsHiddenWithRoom
        }
        set {
            guard newValue != store.settings.menuBar.showsHiddenWithRoom else { return }
            withMutation(keyPath: \.showsHiddenWithRoom) {
                updateSettings { $0.menuBar.showsHiddenWithRoom = newValue }
            }
            noteRoomSetting()
        }
    }

    /// Visible items under a display's notch move into Hidden (HIDE-08, R2 and R6 of slice 10), in `settings.json`;
    /// the layout controller, which moves them, reads it there.
    public var moveFromNotch: Bool {
        get {
            access(keyPath: \.moveFromNotch)
            return store.settings.menuBar.moveFromNotch
        }
        set {
            guard newValue != store.settings.menuBar.moveFromNotch else { return }
            withMutation(keyPath: \.moveFromNotch) {
                updateSettings { $0.menuBar.moveFromNotch = newValue }
            }
        }
    }

    /// One display Settings › Menu Bar › Displays lists with its auto-collapse choice (R6 of slice 10).
    public struct DisplayRow: Equatable, Identifiable, Sendable {
        public var key: DisplayKey
        /// The name macOS gives the display, for Settings only; nil when it gives none.
        public var name: String?
        /// Its place among the displays, the main one first.
        public var position: Int

        public var id: DisplayKey { key }

        public init(key: DisplayKey, name: String?, position: Int) {
            self.key = key
            self.name = name
            self.position = position
        }
    }

    /// The displays plugged in now, the main one first (R6 of slice 10).
    public private(set) var connectedDisplays: [DisplayMetrics] = []

    /// The displays Settings lists, each with its own auto-collapse choice: none while one display is plugged in
    /// (R6.c).
    public var displayRows: [DisplayRow] {
        guard connectedDisplays.count > 1 else { return [] }
        return connectedDisplays.enumerated().compactMap { index, display in
            display.key.map { DisplayRow(key: $0, name: display.name, position: index + 1) }
        }
    }

    /// Reads the settings again, as after Reset All Settings, and draws them.
    public func reloadSettings() {
        displayRecords = store.settings.menuBar.displays
        let icon = iconDisplay()
        let reloadedChosen = displayRecords.record(for: icon)?.zones ?? store.settings.menuBar.zonesAtQuit
        chosen = reloadedChosen
        withMutation(keyPath: \.moveFromNotch) {}
        withMutation(keyPath: \.iconStyle) {}
        withMutation(keyPath: \.dividerLines) {}
        withMutation(keyPath: \.dividerGap) {}
        withMutation(keyPath: \.autoCollapse) {}
        withMutation(keyPath: \.autoCollapseDelay) {}
        onIconStyleChange?(iconStyle)
        settingsChanged()
        if isPlaced, restoreDone, !uncleanStart, problem == nil, visibility != withLeases(reloadedChosen) {
            change(to: reloadedChosen, cause: .settings, display: nil)
        }
    }

    private func updateSettings(_ change: (inout NookBarSettings) -> Void) {
        var settings = store.settings
        change(&settings)
        if settings != store.settings {
            store.update(settings)
        }
    }

    /// Called when the icon's style changes, so that the status item draws it.
    @ObservationIgnored public var onIconStyleChange: ((IconStyle) -> Void)?

    @ObservationIgnored public var onEvent: ((ZoneEvent) -> Void)?
    /// Called whenever `visibility` changes, so that the icon can turn (HIDE-28).
    @ObservationIgnored public var onVisibilityChange: ((ZoneVisibility) -> Void)?
    /// Called after an arrow's press collapses Hidden, so that the pointer reveal does not open it again from where the
    /// pointer rests; not after Always hidden's arrow, which leaves Hidden shown, nor after a collapse refused (R4 of
    /// SPEC-FURL-2026-11-19-002, review W3).
    @ObservationIgnored public var onArrowCollapse: (() -> Void)?
    /// The display whose menu bar the pointer is on as an arrow is pressed, so that the press counts for it as the icon's
    /// click does (HIDE-09, review W5 of SPEC-FURL-2026-11-19-002); nil counts it for the icon's display.
    @ObservationIgnored public var pressDisplay: (() -> DisplayKey?)?
    /// Called when `pressShieldFacts` may have changed: NookBar's items are placed, a change of the zones begins or ends,
    /// or an item's window moves or is covered, also while a mouse button is held (R3 of SPEC-FURL-2026-11-24-002).
    @ObservationIgnored public var onPressShieldFactsChange: (() -> Void)?
    /// Called when a user-triggered collapse clears active rule leases (`F2`/`A2`).
    @ObservationIgnored public var onRuleLeasesCleared: (() -> Void)?
    /// Called once each time every zone has finished showing at the user's request, so that NookBar reads the bar with
    /// every item in it (R10), and once in each episode of NookBar's items out of order, once every zone shows, so that
    /// `LayoutController` can put them back in order (R1 of SPEC-FURL-2026-11-19-001); never for another show NookBar
    /// makes itself.
    @ObservationIgnored public var onEveryZoneShown: (() -> Void)?
    /// Asked when auto-collapse is due (HIDE-05, R9 of slice 6): true keeps Hidden shown and collapses Always hidden
    /// only. Nil collapses every zone, as before.
    @ObservationIgnored public var keepsHiddenOnAutoCollapse: (@MainActor () async -> Bool)?
    /// R1, R2 of SPEC-FURL-2026-11-20-003: whether the display a key names has room for the Visible and Hidden items, as
    /// the secondary bar's last full reading and the front app's menus tell it; nil when no display has that key.
    @ObservationIgnored public var answersRoom: (@MainActor (DisplayKey?) async -> RoomAnswer?)?
    /// The saved layout of the profile in use, which says what the owner keeps in Always hidden; nil without one (R3 of
    /// SPEC-FURL-2026-11-21-001).
    @ObservationIgnored public var savedArrangement: (@MainActor () -> Arrangement?)?

    @ObservationIgnored private let icon: any StatusItemHosting
    @ObservationIgnored private let makeItem: (ControlItem) -> any StatusItemHosting
    @ObservationIgnored private let store: any SettingsStoring
    /// The displays, the main display first, with their keys (HIDE-09).
    @ObservationIgnored private let displays: () -> [DisplayMetrics]
    /// The key of the display that shows NookBar's icon now, nil when unknown (HIDE-09).
    @ObservationIgnored private let iconDisplay: () -> DisplayKey?
    /// Whether Mission Control covers a display now, which hides NookBar's icon while the main menu bar stays on screen
    /// (finding 35, T4 of SPEC-FURL-2026-11-13-002).
    @ObservationIgnored private let missionControlOpen: () -> Bool
    @ObservationIgnored private let windows: any MenuBarWindowChecking
    /// Whether the pointer is in the menu bar, which a recovery waits for as an auto-collapse does (review F27).
    @ObservationIgnored private let pointerInMenuBar: () -> Bool
    /// The next try of a recovery that waited for an open menu or the pointer in the menu bar (review F27).
    @ObservationIgnored private var recoveryWait: Task<Void, Never>?
    @ObservationIgnored private let animation: LengthAnimation
    @ObservationIgnored private let collapser: AutoCollapser
    @ObservationIgnored private let collapseAfterLaunch: Bool
    @ObservationIgnored private let settleTime: Duration
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var lengths = CollapsedLength()
    @ObservationIgnored private var items: [ControlItem: any StatusItemHosting] = [:]
    /// The zones the user, a restore or auto-collapse last chose; what NookBar forces shown never changes it.
    @ObservationIgnored private var chosen: ZoneVisibility
    @ObservationIgnored private var launchScanEnded = false
    @ObservationIgnored private var restoreDone = false
    @ObservationIgnored private var alwaysHiddenOccupants: Bool?
    /// Every item left of the always-hidden divider counted, on the reading `countedReading` (R3.i).
    @ObservationIgnored private var alwaysHiddenAnyItems: Bool?
    /// The last reading that counted Always hidden, counted again when the saved layout changes (R3.h).
    @ObservationIgnored private var countedReading: MenuBarReading?
    private var alwaysHiddenHasItems: Bool { alwaysHiddenOccupants == true }
    private var alwaysHiddenEmpty: Bool { alwaysHiddenOccupants == false }
    public var alwaysHiddenIsEmpty: Bool { alwaysHiddenEmpty }
    /// Whether the last reading that counted Always hidden found any item left of its divider, counted or not (R3.i of
    /// SPEC-FURL-2026-11-21-001): compact Always hidden then shows those items, which a click there must leave alone.
    /// With no such reading, whether Always hidden counts items.
    public var alwaysHiddenHoldsItems: Bool { alwaysHiddenAnyItems ?? !alwaysHiddenEmpty }
    /// The layout's states changed while a change was under way, as Always hidden's occupants or a setting (the lines, the
    /// gap): they apply once the change is checked (review W2 of SPEC-FURL-2026-11-19-002).
    @ObservationIgnored private var pendingAlwaysHiddenRefresh = false
    /// Re-lengths in a row whose check still found NookBar's windows on another width (R1.d of SPEC-FURL-2026-11-19-003).
    @ObservationIgnored private(set) var relengthsInARow = 0
    private static let relengthLimit = 3
    /// The width the lengths now set were computed for (R1, R2 of SPEC-FURL-2026-11-19-003).
    @ObservationIgnored private var appliedWidth: Double?
    /// The pair the lengths now set were taken from (R2, R3 of SPEC-FURL-2026-11-20-001).
    @ObservationIgnored private var appliedPair: CollapsedPair?
    /// macOS dropped the Hidden zone's filler once since NookBar started, so it stays at 0 pt (R4.c of
    /// SPEC-FURL-2026-11-24-004).
    @ObservationIgnored private var fillerOff = false
    @ObservationIgnored private let marginTrimmer: any ControlMarginTrimming
    /// AppKit kept its 16 pt outer margin on a trimmed control item once since NookBar started, so margin trimming
    /// stays off for the session (`SPEC-FURL-2026-11-24-005` R1.c).
    @ObservationIgnored private var marginTrimDisabled = false
    /// Non-blocking look at trimmed windows after `apply` sets them without going through `settle()`, as at launch or
    /// when a setting changes (`SPEC-FURL-2026-11-24-005` R1.c, review F1).
    @ObservationIgnored private var marginTrimLook: Task<Void, Never>?
    /// The width of the display NookBar's windows were last seen on, kept while the icon's window reads unplaced.
    @ObservationIgnored private var lastWidth: Double?
    /// The cause of the change under way or last made, so that a re-length's check takes a second look (R1).
    @ObservationIgnored private var changeCause: Cause?
    /// A recovery was made in this episode: no other until the user's next change (R3.d of SPEC-FURL-2026-11-19-003).
    @ObservationIgnored private var recoveredInEpisode = false
    @ObservationIgnored private var placingRetry: Task<Void, Never>?
    @ObservationIgnored private var placingRetries = 0
    private static let placingRetryLimit = 3
    private static let placingRetryDelay: Duration = .milliseconds(50)
    /// A zone the user opened (a click or Settings) shows, so that auto-collapse runs (HIDE-04, R6).
    @ObservationIgnored private var userOpened = false
    /// True from a change until its outcome is checked, so that the windows moving meanwhile are not taken for the
    /// user's ⌘-drags.
    @ObservationIgnored private(set) var isChanging = false {
        didSet {
            // R3.a of SPEC-FURL-2026-11-24-002: the press shields go as a change begins, before a length is written,
            // and come back once it has ended.
            if isChanging != oldValue {
                onPressShieldFactsChange?()
            }
        }
    }
    /// The check a change makes once the menu bar has settled; a later change drops it (finding 31).
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// The second look at NookBar's items after a window move read them out of order: macOS moves its windows one
    /// after another (finding 31).
    @ObservationIgnored private var orderCheck: Task<Void, Never>?
    /// The look at the Hidden zone's filler that waits for NookBar's windows to be still (R3 of
    /// SPEC-FURL-2026-11-24-004).
    @ObservationIgnored private var fillerLook: Task<Void, Never>?
    /// The check that first read NookBar's items out of order since a check last read them in order or a change began,
    /// for the log line before every zone shows for the order (R6 of SPEC-FURL-2026-11-19-005).
    @ObservationIgnored private var orderSite: OrderCheck?
    /// A change's own check read NookBar's items out of order and its second look is still to come: the first in-order
    /// read after it runs the rest of that check (review F31 of SPEC-FURL-2026-11-19-005).
    @ObservationIgnored private var lookFinishesChange = false
    /// The lines a change draws once its check has run on a still bar, so that none is drawn on a window macOS still
    /// slides into place; computed with the change's lengths (finding 31).
    @ObservationIgnored private var pendingLines: [ControlItem: ControlState]?
    /// The cause of a collapse asked while a change ran on frames macOS was still sliding. Its choice is already in
    /// `chosen`; the zones go there, with the zones leases hold, once that change's check finds the items in order, and
    /// a newer change or a problem drops it (finding 31).
    @ObservationIgnored private var waitingCollapse: Cause?

    /// Whether a zone may collapse: now, never (a problem or the lengths ran out), or once the change under way has
    /// been checked.
    private enum CollapseAnswer {
        case now
        case refused
        case afterTheChange
    }
    /// The second look at an icon that stopped being drawn while the main menu bar was on screen (finding 28).
    @ObservationIgnored private var iconRoomCheck: Task<Void, Never>?
    /// How many runs of arranging hold every zone shown (D9).
    @ObservationIgnored private var arrangingHolds = 0
    /// Zone controls requested untrimmed for an empty-zone drop or control repair while `arrangingHolds > 0`.
    @ObservationIgnored private var untrimmedControls: Set<ControlItem> = []
    /// The change asked for while a run held the zones, made once it ends.
    @ObservationIgnored private var heldChange: (target: ZoneVisibility, cause: Cause, display: DisplayKey?)?
    /// The display whose change of the zones came last, whose auto-collapse choice applies (HIDE-09, R4 of slice 10).
    @ObservationIgnored private var triggerDisplay: DisplayKey?
    /// The most looks, a settle time apart, that NookBar waits for a held mouse button before it judges its items anyway:
    /// a button that reads held this long may be a mouse-down whose mouse-up never came (R3.c of SPEC-FURL-2026-11-19-001).
    static let buttonWaitLooks = 100
    /// Whether a mouse button is held now (R3 of SPEC-FURL-2026-11-19-001).
    @ObservationIgnored private let mouseButtonDown: () -> Bool
    /// The looks waited for the held button so far: they count from the first look that found it held, across every
    /// move of NookBar's windows meanwhile, and start again only once it reads released (R3.c, review W1).
    @ObservationIgnored private var buttonWaitLooksUsed = 0
    /// The display that showed NookBar's icon at the restore or the last display change it applied (R4).
    @ObservationIgnored private var lastIconDisplay: DisplayKey?
    /// The look at the icon's display a display change starts (R4).
    @ObservationIgnored private var displayCheck: Task<Void, Never>?
    /// How long after a display change NookBar looks at the display that shows its icon (R4).
    static let displayCheckDelay = Duration.seconds(1)
    /// A change to every zone shown at the user's request that the next settled check announces (R10).
    @ObservationIgnored private var announceShown = false
    /// Whether this episode of NookBar's items out of order has asked for a reading (R1 of SPEC-FURL-2026-11-19-001).
    @ObservationIgnored private var askedReadingForOrder = false
    /// The zones delegated clicks hold shown, by lease (slice 6, D7).
    @ObservationIgnored private var leases: [UUID: Zone] = [:]
    /// The zones rules hold shown (slice 9, D3): like a lease, but kept apart, since `isLeased` times an item's shortcut
    /// by the delegated click's lease alone (R6.h).
    @ObservationIgnored private var ruleLeases: [UUID: Zone] = [:]
    /// Hidden held shown on a display with room for every Visible and Hidden item (HIDE-05, R9 of slice 6, R1 of
    /// SPEC-FURL-2026-11-20-003): like a lease, it changes nothing the user chose, so a later launch restores the zones as
    /// the user left them.
    @ObservationIgnored private var roomHold = false
    /// The user collapsed Hidden on the display in use: no room check holds it there until NookBar's windows go to
    /// another display, NookBar launches again or the setting is turned on again (R3 of SPEC-FURL-2026-11-20-003).
    @ObservationIgnored private var roomOverride = false
    /// The display NookBar's windows were on at the last check that read them in order (R1 of SPEC-FURL-2026-11-20-003).
    @ObservationIgnored private var inUseDisplay: DisplayKey?
    /// The last answer each display had from a full reading, which a change of the display in use takes at once (R1).
    @ObservationIgnored private var roomAnswers: [DisplayKey: Bool] = [:]
    /// A hold that changed while a change or a waiting return kept it from the zones (review F9 of the spec review).
    @ObservationIgnored private var roomPending = false
    /// The room check under way (R1 of SPEC-FURL-2026-11-20-003).
    @ObservationIgnored private var roomCheck: Task<Void, Never>?
    /// The room setting as NookBar last acted on it, so that a reset that turns it on or off is acted on once (R3.e).
    @ObservationIgnored private var roomSettingSeen = true
    /// The wide-display check of an auto-collapse under way (R9 of slice 6).
    @ObservationIgnored private var autoCollapseCheck: Task<Void, Never>?

    public init(
        icon: any StatusItemHosting,
        makeItem: @escaping (ControlItem) -> any StatusItemHosting,
        store: any SettingsStoring,
        windows: any MenuBarWindowChecking,
        pointerInMenuBar: @escaping () -> Bool,
        reduceMotion: @escaping () -> Bool,
        ticker: any FrameTicker,
        uncleanStart: Bool,
        collapseAfterLaunch: Bool = false,
        settleTime: Duration = .milliseconds(300),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        displays: @escaping () -> [DisplayMetrics] = { [] },
        iconDisplay: @escaping () -> DisplayKey? = { nil },
        missionControlOpen: @escaping () -> Bool = { false },
        mouseButtonDown: @escaping () -> Bool = { false },
        marginTrimmer: any ControlMarginTrimming = UntrimmedControlMargins()
    ) {
        self.mouseButtonDown = mouseButtonDown
        self.icon = icon
        self.makeItem = makeItem
        self.store = store
        self.roomSettingSeen = store.settings.menuBar.showsHiddenWithRoom
        self.displays = displays
        self.iconDisplay = iconDisplay
        self.missionControlOpen = missionControlOpen
        displayRecords = store.settings.menuBar.displays
        self.windows = windows
        self.pointerInMenuBar = pointerInMenuBar
        self.uncleanStart = uncleanStart
        self.collapseAfterLaunch = collapseAfterLaunch
        self.settleTime = settleTime
        self.sleep = sleep
        self.marginTrimmer = marginTrimmer
        chosen = store.settings.menuBar.zonesAtQuit
        animation = LengthAnimation(ticker: ticker, reduceMotion: reduceMotion)
        collapser = AutoCollapser(
            sleep: sleep, pointerInMenuBar: pointerInMenuBar, menuOpen: { windows.isMenuOpen })
        collapser.onCollapse = { [weak self] in
            self?.collapseAutomatically()
        }
        animation.onFrame = { [weak self] in
            self?.lengthFrames += 1
        }
    }

    /// The width of the display the icon is on (R3): NookBar's windows' display, else the last one they were seen on,
    /// else `DividerLength.measuredWidth` (R1 of SPEC-FURL-2026-11-19-003). With fewer than two displays connected the
    /// lengths follow it; with more, it picks the width a drop lowers (R3 of SPEC-FURL-2026-11-20-001).
    public var mainDisplayWidth: Double {
        icon.screenWidth ?? lastWidth ?? DividerLength.measuredWidth
    }

    /// The pair a zone collapses with now (R1 of SPEC-FURL-2026-11-20-001, R1 of SPEC-FURL-2026-11-21-001).
    public var collapsedPair: CollapsedPair {
        pair(for: nil)
    }

    /// The pair for NookBar's windows on a display `width` points wide, else on the display they are on (D1 of
    /// SPEC-FURL-2026-11-22-002): with displays of different widths the spanning pair, the same whichever display holds
    /// the windows, which hid the items on both bars with no « on either in G11 runs 7 and 8; with one width, its even
    /// pair.
    private func pair(for width: Double?) -> CollapsedPair {
        lengths.pair(forWidths: displayWidths(for: width))
    }

    /// The widths the collapsed pair is taken for (D1 of SPEC-FURL-2026-11-20-001, ADR-FURL-2026-11-25-002): every
    /// connected display's, and the windows' display's when known, while two or more displays are connected; else
    /// `width`, or the display NookBar's windows are on, as before.
    private func displayWidths(for width: Double?) -> [Double] {
        guard connectedDisplays.count >= 2 else { return [width ?? mainDisplayWidth] }
        return connectedDisplays.map(\.frame.width) + (icon.screenWidth.map { [$0] } ?? [])
    }

    public var diagnostics: ZoneDiagnostics {
        ZoneDiagnostics(
            visibility: visibility, collapsed: collapsedPair, mainDisplayWidth: mainDisplayWidth,
            rememberedDisplays: displayRecords.count)
    }

    /// Makes the dividers, the extensions and the filler one after another, each once AppKit has placed the one before,
    /// so that each lands left of the one before (R1); then shows every zone, as every launch starts. It runs on the
    /// main actor in so many words, as AppKit needs, whatever task starts it.
    @MainActor
    public func start() async {
        connectedDisplays = displays()
        var unplaced = false
        for control in ControlItem.creationOrder {
            let item = control == .icon ? icon : makeItem(control)
            items[control] = item
            item.onChange = { [weak self] in
                // R3.d of SPEC-FURL-2026-11-24-002: before `itemChanged()`'s guards, so that a press shield follows its
                // item's window at once, also while a change runs or a mouse button is held.
                self?.onPressShieldFactsChange?()
                self?.itemChanged()
            }
            if control.isExtension {
                item.onPress = { [weak self] in
                    self?.arrowPressed(control)
                }
            }
            var waited = Duration.zero
            while item.controlFrame.frame.minX == 0, waited < .seconds(1) {
                try? await pause(sleep, for: .milliseconds(25))
                waited += .milliseconds(25)
            }
            if item.controlFrame.frame.minX == 0 {
                // NookBar hides without its filler (R4 of SPEC-FURL-2026-11-24-004): the log says so, no flag does.
                unplaced = unplaced || !control.isFiller
                onEvent?(.placingTimedOut(control))
            }
        }
        let order = ControlItem.allCases
        onEvent?(.placed(order, xs: order.map { items[$0]?.controlFrame.frame.minX ?? 0 }))
        if uncleanStart {
            var settings = store.settings
            settings.layoutUnsettled = true
            store.update(settings)
        }
        apply(.allShown, animated: false)
        // Every launch starts with Hidden shown, so a chevron starts turned (HIDE-28).
        onVisibilityChange?(visibility)
        isPlaced = true
        onPressShieldFactsChange?()
        if unplaced {
            flag(.notPlaced)
        }
        if uncleanStart {
            onEvent?(.keptShownAfterUncleanSession)
        }
        restoreIfReady()
    }

    /// The launch scan answered, failed or timed out: the zones may now collapse back as saved (R8).
    public func noteLaunchScanEnded() {
        launchScanEnded = true
        restoreIfReady()
    }

    /// A reading taken with every zone shown says whether Always hidden has items or is empty (R4, SPEC-FURL-2026-11-16-002),
    /// and, as a full one, how much room the display in use has (R1 of SPEC-FURL-2026-11-20-003).
    public func noteReading(_ reading: MenuBarReading, mainMenuBarOnScreen: Bool = true) {
        if reading.placesEveryZone(mainMenuBarOnScreen: mainMenuBarOnScreen) {
            checkRoom()
        }
        // R3 of SPEC-FURL-2026-11-21-001: another app's named item counts only when the saved layout keeps it there.
        guard reading.isComplete, mainMenuBarOnScreen,
            let occupants = reading.hasAlwaysHiddenOccupants(saved: savedArrangement?())
        else { return }
        countedReading = reading
        alwaysHiddenAnyItems = reading.hasAlwaysHiddenOccupants
        noteAlwaysHiddenOccupants(occupants)
    }

    /// The saved layout changed, as when a reading was recorded, the profile in use changed or a mode began or ended:
    /// Always hidden is counted again on the last reading that counted it, so that an item the owner now keeps there
    /// counts at once (R3.h of SPEC-FURL-2026-11-21-001).
    public func savedArrangementChanged() {
        guard let reading = countedReading, let occupants = reading.hasAlwaysHiddenOccupants(saved: savedArrangement?())
        else { return }
        noteAlwaysHiddenOccupants(occupants)
    }

    /// Sets whether Always hidden holds items and, when that changes the lengths, applies them (R4 of
    /// SPEC-FURL-2026-11-16-002).
    private func noteAlwaysHiddenOccupants(_ occupants: Bool) {
        let beforeStates = layoutStates(for: visibility)
        alwaysHiddenOccupants = occupants
        let afterStates = layoutStates(for: visibility)
        guard afterStates != beforeStates, isPlaced else { return }
        if isChanging {
            pendingAlwaysHiddenRefresh = true
            return
        }
        pendingAlwaysHiddenRefresh = false
        // A collapse that waits for a second look is made by this refresh's own check, as a re-length keeps it (review
        // F33 of SPEC-FURL-2026-11-19-005).
        let waiting = waitingCollapse
        beginChange()
        waitingCollapse = waiting
        apply(visibility, animated: false) { [weak self] in
            self?.settle()
        }
    }

    /// A click on the icon (R2); the menu is the status item's.
    public func click(_ action: IconClick.Action) {
        click(action, from: nil)
    }

    /// A click on the icon from `display`'s menu bar, nil for the display that shows the icon (HIDE-09, R4 of slice 10).
    public func click(_ action: IconClick.Action, from display: DisplayKey?) {
        var target = visibility
        switch action {
        case .toggleHidden: target.toggle(.hidden)
        case .toggleAlwaysHidden: target.toggle(.alwaysHidden)
        case .openMenu: return
        }
        change(to: target, cause: .click, display: display ?? iconDisplay())
    }

    /// Show Hidden Items in Settings: Hidden opens as a click opens it.
    public func showHiddenItems(from display: DisplayKey? = nil) {
        var target = visibility
        target.show(.hidden)
        change(to: target, cause: .settings, display: display ?? iconDisplay())
    }

    /// Every zone shows as the user asked, as after adding a spacer, a group or a widget, which macOS puts at the left
    /// end of the menu bar (slice 6, R5): auto-collapse follows as after a click.
    public func showEveryZone(from display: DisplayKey? = nil) {
        change(to: .allShown, cause: .settings, display: display ?? iconDisplay())
    }

    /// A press on an extension's arrow collapses its zone as the icon's click does: Hidden's arrow hides Hidden and Always
    /// hidden, Always hidden's arrow Always hidden only. It never opens a zone, so a press racing auto-collapse or a
    /// collapse already under way changes nothing (R3 of SPEC-FURL-2026-11-19-002).
    private func arrowPressed(_ control: ControlItem) {
        guard dividerGap == .arrow, let zone = control.zone, isPlaced, visibility.isShown(zone) else { return }
        var target = visibility
        target.hide(zone)
        change(to: target, cause: .click, display: pressDisplay?() ?? iconDisplay())
        if zone == .hidden, !chosen.isShown(.hidden) {
            onArrowCollapse?()
        }
    }

    /// Tries the waiting recovery again after `delay`, unless a change has dropped it meanwhile (review F27).
    private func waitForRecovery(after delay: Duration) {
        recoveryWait?.cancel()
        let sleep = sleep
        recoveryWait = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: delay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.recoveryWait = nil
            guard !self.isChanging, self.waitingCollapse == .recovered else { return }
            self.makeWaitingCollapse()
        }
    }

    /// Hide Items in Settings: every zone collapses.
    public func hideItems(from display: DisplayKey? = nil) {
        change(to: .collapsed, cause: .settings, display: display ?? iconDisplay())
    }

    // MARK: - Displays (HIDE-09, slice 10)

    /// `display`'s auto-collapse choice (R3, R4).
    public func autoCollapseChoice(for display: DisplayKey) -> AutoCollapseChoice {
        displayRecords.autoCollapseChoice(for: display)
    }

    /// Sets `display`'s auto-collapse choice and writes it at once, with what NookBar remembers of every display (R3).
    public func setAutoCollapseChoice(_ choice: AutoCollapseChoice, for display: DisplayKey) {
        guard choice != displayRecords.autoCollapseChoice(for: display) else { return }
        displayRecords.setAutoCollapse(choice, for: display)
        updateSettings { $0.menuBar.displays = displayRecords }
        if !autoCollapses(for: triggerDisplay) {
            collapser.cancel()
        }
    }

    /// Whether a zone the user opened from `display` collapses on its own: its own choice, else the shared setting (R4).
    private func autoCollapses(for display: DisplayKey?) -> Bool {
        displayRecords.autoCollapses(for: display, shared: store.settings.menuBar.autoCollapse)
    }

    /// The lines or the auto-collapse settings changed.
    public func settingsChanged() {
        if !autoCollapses(for: triggerDisplay) {
            collapser.cancel()
        }
        noteRoomSetting()
        if isPlaced, !isChanging {
            apply(visibility, animated: false)
        } else if isPlaced {
            // A change under way set its lengths and lines with the settings it began with (review W2).
            pendingAlwaysHiddenRefresh = true
        }
    }

    /// The displays changed: the collapsed pair follows the displays connected now (R4 of SPEC-FURL-2026-11-20-001), and
    /// a display whose width has lowerings left may collapse again.
    public func displaysChanged() {
        connectedDisplays = displays()
        guard isPlaced else { return }
        if problem == .lengthsExhausted,
            !lengths.isExhausted(forWidth: collapsedPair.servingWidth(windows: mainDisplayWidth))
        {
            problem = nil
        }
        // The wide display that held Hidden shown may be gone: the zones go back to the user's choice. Where Hidden is held
        // for the room, the display check a second later judges the display in use again instead (R1.e of
        // SPEC-FURL-2026-11-20-003).
        if roomHold, !showsHiddenWithRoom {
            roomHold = false
            returnToChosen(cause: .autoCollapse)
        }
        if !isChanging, visibility != .allShown {
            beginChange()
            apply(visibility, animated: false) { [weak self] in
                self?.settle()
            }
        } else if isChanging {
            // A change under way set the pair for the displays it began with; its check applies the new one (R4.d).
            pendingAlwaysHiddenRefresh = true
        }
        lookAtIconDisplay()
    }

    /// Looks at the display that shows NookBar's icon `displayCheckDelay` after a display change, once macOS has moved
    /// the icon's window, and applies its record when the icon came to another display (HIDE-09, R4 of slice 10).
    private func lookAtIconDisplay() {
        displayCheck?.cancel()
        let sleep = sleep
        displayCheck = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: Self.displayCheckDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.displayCheck = nil
            self.applyIconDisplay()
            // The displays changed: the display in use is judged again, as when the windows move (R1.e).
            if !self.isChanging {
                self.noteDisplayInUse()
                self.applyRoomIfPending()
            }
            self.checkRoom()
        }
    }

    /// Applies the zones of the record of the display that now shows NookBar's icon, as the restore would, only once the
    /// launch's restore ran, after a clean start and with no problem (HIDE-17, HIDE-23, R4.c, R4.f); a run that holds
    /// the zones keeps the change for its end, as it does a click.
    private func applyIconDisplay() {
        // An icon whose display is unknown for a moment, as when macOS hides it for lack of room, moved nowhere.
        guard let icon = iconDisplay() else { return }
        // The first display NookBar knows the icon on, as after a restore that did not know it, is no move to apply
        // (review F2).
        guard let last = lastIconDisplay else {
            lastIconDisplay = icon
            return
        }
        guard icon != last, isPlaced, restoreDone, !uncleanStart, problem == nil else { return }
        lastIconDisplay = icon
        guard let record = displayRecords.record(for: icon) else { return }
        guard let zones = record.zones else {
            // A record that holds only a choice still comes first (R3).
            displayRecords.use(icon)
            return
        }
        change(to: zones, cause: .display, display: icon)
    }

    /// Keeps the zones the user last chose for the next launch (R7, R8).
    public func saveState() {
        var settings = store.settings
        settings.menuBar.zonesAtQuit = chosen
        settings.menuBar.displays = displayRecords
        if settings != store.settings {
            store.update(settings)
        }
    }

    // MARK: - Leases (slice 6, D7)

    /// Shows `zone` for a delegated click until `endLease(_:)`, at once and without the spring (Q3), and without
    /// changing the zones the user chose; Always hidden shows Hidden with it.
    public func beginLease(_ zone: Zone) -> UUID {
        let id = UUID()
        leases[id] = zone
        showLeased(zone)
        return id
    }

    /// Shows `zone` for a rule until `endLease(_:)` (RULE-09, R6 of slice 9), as `beginLease` does; it does not count
    /// for `isLeased`.
    public func beginRuleLease(_ zone: Zone) -> UUID {
        let id = UUID()
        ruleLeases[id] = zone
        showLeased(zone)
        return id
    }

    /// Shows a zone a lease holds, at once and without the spring, unless the items are not placed or a run holds them.
    private func showLeased(_ zone: Zone) {
        guard isPlaced, arrangingHolds == 0 else { return }
        var target = visibility
        target.show(zone)
        if target != visibility {
            move(to: target, cause: .lease, animated: false)
        }
    }

    /// Ends a lease: the zones go back to what the user chose, with the other leases' zones still shown, through the
    /// checks every collapse makes.
    public func endLease(_ id: UUID) {
        guard leases.removeValue(forKey: id) != nil || ruleLeases.removeValue(forKey: id) != nil else { return }
        returnToChosen(cause: .lease)
    }

    /// Goes back to the zones the user chose with the zones still held shown, unless every zone stays shown on purpose:
    /// before the launch's restore, after an unclean start the user has not collapsed since (HIDE-17), for a problem
    /// (HIDE-23) or while a run of arranging holds them (INV1: a lease or a hold only ever shows).
    private func returnToChosen(cause: Cause) {
        guard isPlaced, arrangingHolds == 0, restoreDone, !uncleanStart, problem == nil else { return }
        let target = withLeases(chosen)
        guard target != visibility else { return }
        if Self.collapses(from: visibility, to: target) {
            switch mayCollapse() {
            case .now:
                break
            case .refused:
                return
            case .afterTheChange:
                waitingCollapse = cause
                return
            }
        }
        move(to: target, cause: cause)
    }

    public func holdsLease(_ id: UUID) -> Bool {
        leases[id] != nil || ruleLeases[id] != nil
    }

    /// Whether a delegated click holds a zone now, for the latency of an item's shortcut (R7 of slice 7, Q10).
    public var isLeased: Bool {
        !leases.isEmpty
    }

    public func isSettled(showing zone: Zone) -> Bool {
        isPlaced && visibility.isShown(zone) && !isChanging
    }

    /// `target` with every leased zone shown.
    private func withLeases(_ target: ZoneVisibility) -> ZoneVisibility {
        var result = target
        for zone in Array(leases.values) + Array(ruleLeases.values) {
            result.show(zone)
        }
        if roomHold {
            result.show(.hidden)
        }
        return result
    }

    /// Auto-collapse (HIDE-04), which on a display with room for Hidden collapses Always hidden only: with Show Hidden
    /// items on a display with room, on the display in use unless the user collapsed Hidden there (R1.d, R3.f of
    /// SPEC-FURL-2026-11-20-003); without it, on a main display wider than 2560 pt (HIDE-05, R9).
    private func collapseAutomatically() {
        autoCollapseCheck?.cancel()
        autoCollapseCheck = nil
        if showsHiddenWithRoom {
            // The answer NookBar has at once, the last full reading's for this display or its notch's, so that the
            // collapse never waits for NookBarScanner while a menu may open under it; the room checks ask anew (review
            // F4 of SPEC-FURL-2026-11-20-003).
            if !roomOverride, let answer = roomAnswerNow(for: inUseDisplay ?? iconDisplay()) {
                holdForRoom(answer)
            } else {
                roomHold = false
            }
            change(to: .collapsed, cause: .autoCollapse, display: triggerDisplay)
            return
        }
        guard let keeps = keepsHiddenOnAutoCollapse else {
            change(to: .collapsed, cause: .autoCollapse, display: triggerDisplay)
            return
        }
        autoCollapseCheck = Task { @MainActor [weak self] in
            let keep = await keeps()
            guard let self, !Task.isCancelled else { return }
            self.autoCollapseCheck = nil
            // Hidden is held, not chosen: the zones the user chose, and saves, collapse as before.
            self.roomHold = keep
            self.change(to: .collapsed, cause: .autoCollapse, display: self.triggerDisplay)
        }
    }

    // MARK: - Room (R1, R3, R7 of SPEC-FURL-2026-11-20-003)

    /// The answer NookBar has at once for the display `key` names: its last answer from a full reading, else whether it
    /// has no notch; nil when no connected display has that key.
    private func roomAnswerNow(for key: DisplayKey?) -> RoomAnswer? {
        guard let key, let display = connectedDisplays.first(where: { $0.key == key }) else { return nil }
        return RoomCheck.answer(fits: roomAnswers[key], on: display)
    }

    /// Keeps a full reading's answer for the display it is about, so that a later change of the display in use takes it
    /// at once; returns `answer`.
    private func noteRoomAnswer(_ answer: RoomAnswer?, for key: DisplayKey?) -> RoomAnswer? {
        if let answer, answer.basis == .reading, let key {
            roomAnswers[key] = answer.hasRoom
        }
        return answer
    }

    /// Holds Hidden shown, or stops, as `answer` says, logging a change (R7); true when the hold changed.
    @discardableResult
    private func holdForRoom(_ answer: RoomAnswer) -> Bool {
        guard answer.hasRoom != roomHold else { return false }
        roomHold = answer.hasRoom
        onEvent?(
            .room(
                hold: answer.hasRoom, display: DisplayPosition.of(inUseDisplay, in: connectedDisplays),
                basis: answer.basis))
        return true
    }

    /// NookBar's windows read in order: on a display other than at the last such check, that display's hold is set at
    /// once, so that a return to the user's choice in this same check takes it, and the user's choice on the last
    /// display no longer counts (R1, R3; review F2 and F3 of the spec review). The room is then asked again.
    private func noteDisplayInUse() {
        guard restoreDone, let key = iconDisplay(), key != inUseDisplay else { return }
        inUseDisplay = key
        roomOverride = false
        guard showsHiddenWithRoom else { return }
        if let answer = roomAnswerNow(for: key), holdForRoom(answer) {
            roomPending = true
        }
        checkRoom()
    }

    /// Takes a changed hold to the zones once no change runs. A return that waits, as a recovery does while the pointer
    /// is in the menu bar, reads the hold when it runs, so nothing is moved for it here (review F9 of the spec review).
    private func applyRoomIfPending() {
        guard roomPending, !isChanging else { return }
        roomPending = false
        guard waitingCollapse == nil else { return }
        returnToChosen(cause: .room)
    }

    /// Asks how much room the display in use has, from the last full reading when there is one, and holds Hidden or stops
    /// (R1, R2); never while the setting is off or after the user collapsed Hidden on this display (R3).
    private func checkRoom() {
        guard showsHiddenWithRoom, !roomOverride, restoreDone, let answers = answersRoom else { return }
        roomCheck?.cancel()
        let key = inUseDisplay ?? iconDisplay()
        roomCheck = Task { @MainActor [weak self] in
            let answer = await answers(key)
            guard let self, !Task.isCancelled else { return }
            self.roomCheck = nil
            guard self.showsHiddenWithRoom, !self.roomOverride, key == (self.inUseDisplay ?? self.iconDisplay()),
                let answer = self.noteRoomAnswer(answer, for: key), self.holdForRoom(answer)
            else { return }
            self.roomPending = true
            self.applyRoomIfPending()
        }
    }

    /// The room setting turned on or off, here or by Reset All Settings: on, the display in use is judged afresh; off,
    /// the zones go back to the user's choice (R3.e).
    private func noteRoomSetting() {
        let on = showsHiddenWithRoom
        guard on != roomSettingSeen else { return }
        roomSettingSeen = on
        roomCheck?.cancel()
        roomCheck = nil
        roomOverride = false
        if on {
            inUseDisplay = nil
            noteDisplayInUse()
        } else if roomHold {
            roomHold = false
            roomPending = true
        }
        applyRoomIfPending()
    }

    // MARK: - Arranging (D9)

    /// Every item placed and no problem flagged, so that NookBar may arrange items.
    public var canArrange: Bool {
        isPlaced && problem == nil
    }

    public var isOutOfOrder: Bool {
        problem == .outOfOrder
    }

    /// Each of NookBar's items as AppKit reports it, its frame, whether it is drawn and its `isVisible`: the empty stretch
    /// of HIDE-03 (slice 7, R10).
    public var ownFrames: [ControlItem: ControlFrame] {
        var frames: [ControlItem: ControlFrame] = [:]
        for (control, item) in items {
            frames[control] = item.controlFrame
        }
        return frames
    }

    /// What NookBar's press shields read of its own items (SPEC-FURL-2026-11-24-002): each item's frame and length,
    /// whether the items are placed with no change under way, and the long items set aside. Those come from the check's
    /// pure rule on the frames as they are now, not from the last check made, so that the list never lags a window
    /// macOS has just moved, as under a held mouse button, when `itemChanged()` puts its own check off (review F1).
    public var pressShieldFacts: PressShield.Facts {
        let frames = ownFrames
        let setAside = ControlCheck.check(frames, visibility: visibility, expecting: expectation()).setAside
        return PressShield.Facts(
            frames: frames, lengths: items.mapValues(\.length),
            settled: isPlaced && !isChanging && !animation.isRunning, setAside: Set(setAside))
    }

    /// How many times NookBar wrote its items' lengths: each frame of a change's spring and each change made at once.
    /// A shortcut's latency for the zones ends at the first one after the press (SEARCH-08, R7 of slice 7).
    @ObservationIgnored public private(set) var lengthFrames = 0

    /// Each of NookBar's items from its window's left edge to its right edge, as AppKit reports them (finding 18).
    public var ownSpans: [ControlItem: ClosedRange<Double>] {
        var spans: [ControlItem: ClosedRange<Double>] = [:]
        for (control, item) in items {
            let frame = item.controlFrame.frame
            if frame.minX != 0, frame.width > 0 {
                spans[control] = frame.minX...frame.maxX
            }
        }
        return spans
    }

    /// Shows every zone until `endArranging()`; what the user, a restore or auto-collapse asks meanwhile waits for it.
    public func beginArranging() {
        arrangingHolds += 1
        guard arrangingHolds == 1 else { return }
        collapser.cancel()
        guard isPlaced else { return }
        if visibility != .allShown {
            move(to: .allShown, cause: .arranging, animated: true)
        } else if needsStateRefresh(for: .allShown) {
            beginChange()
            apply(.allShown, animated: false) { [weak self] in
                self?.settle()
            }
        }
    }

    /// Untrims only `controls` while `arrangingHolds > 0`, settling before reporting `everyZoneShown` (`SPEC-25-001` R3).
    public func setUntrimmedControls(_ controls: Set<ControlItem>) {
        guard arrangingHolds > 0 else {
            untrimmedControls = []
            return
        }
        let next = controls.intersection(ControlItem.zoneControls)
        guard next != untrimmedControls else { return }
        untrimmedControls = next
        guard isPlaced else { return }
        if visibility == .allShown, needsStateRefresh(for: .allShown) || isChanging {
            beginChange()
            apply(.allShown, animated: false) { [weak self] in
                self?.settle()
            }
        }
    }

    /// Goes back to the zones last chosen, or to what was asked while the zones were held, through the usual checks.
    public func endArranging() {
        guard arrangingHolds > 0 else { return }
        arrangingHolds -= 1
        guard arrangingHolds == 0 else { return }
        untrimmedControls = []
        restoreIfReady()
        let held = heldChange
        heldChange = nil
        change(
            to: held?.target ?? chosen, cause: held?.cause ?? .arranging, animated: held == nil,
            display: held?.display)
        if isPlaced, !isChanging, needsStateRefresh(for: visibility) {
            let waiting = waitingCollapse
            beginChange()
            waitingCollapse = waiting
            apply(visibility, animated: false) { [weak self] in
                self?.settle()
            }
        }
        // A zone the user opened before the run collapses on its own again after the delay (R6).
        if held == nil, userOpened, autoCollapses(for: triggerDisplay), visibility != .collapsed {
            collapser.start(after: .seconds(store.settings.menuBar.autoCollapseDelay))
        }
        // An episode of NookBar's items out of order that began during the run asks for its reading now (R1.e).
        askReadingForOrder()
    }

    /// Takes the dividers, the extensions and the filler out of the menu bar, as NookBar does when it quits (R7).
    public func removeAll() {
        animation.cancel()
        collapser.cancel()
        placingRetry?.cancel()
        placingRetry = nil
        placingRetries = 0
        autoCollapseCheck?.cancel()
        // Quitting applies no display's record any more (review F1).
        displayCheck?.cancel()
        displayCheck = nil
        leases.removeAll()
        ruleLeases.removeAll()
        roomHold = false
        roomPending = false
        roomCheck?.cancel()
        roomCheck = nil
        settling?.cancel()
        orderCheck?.cancel()
        fillerLook?.cancel()
        marginTrimLook?.cancel()
        marginTrimLook = nil
        untrimmedControls = []
        waitingCollapse = nil
        iconRoomCheck?.cancel()
        for control in ControlItem.allCases where control != .icon {
            items[control]?.remove()
            items[control] = nil
        }
    }

    // MARK: - Changes

    private func restoreIfReady() {
        // A run of arranging holds every zone shown; the restore waits for its end (D9).
        guard isPlaced, launchScanEnded, !restoreDone, arrangingHolds == 0 else { return }
        guard !uncleanStart else {
            restoreDone = true
            // The display a later display change is measured against (R4), and the one in use (R1 of
            // SPEC-FURL-2026-11-20-003).
            if let icon = iconDisplay() {
                lastIconDisplay = icon
                inUseDisplay = icon
            }
            return
        }
        // An item AppKit has not placed yet keeps the restore waiting until a check finds it placed (R8, R9).
        if case .placing = check().placement {
            return
        }
        restoreDone = true
        // HIDE-09 (R4.d): the record of the display that shows NookBar's icon, else the zones the user left.
        let icon = iconDisplay()
        if let icon {
            lastIconDisplay = icon
        }
        // R1.a, R3.d of SPEC-FURL-2026-11-20-003: the hold for the display in use goes with the restore, unless this copy
        // was started to collapse every zone.
        inUseDisplay = icon
        // A copy started to collapse every zone keeps them so, the room checks included, until the display in use
        // changes, as after the user's own collapse (R3.d; found by review F1's fake).
        roomOverride = collapseAfterLaunch
        if showsHiddenWithRoom, !collapseAfterLaunch, let answer = roomAnswerNow(for: icon) {
            holdForRoom(answer)
        }
        let saved =
            collapseAfterLaunch
            ? ZoneVisibility.collapsed
            : displayRecords.zones(for: icon, fallback: store.settings.menuBar.zonesAtQuit)
        change(to: saved, cause: .restore, display: icon)
        // The zones as saved, not as held: a hold changes nothing the user chose.
        onEvent?(.restored(chosen))
        checkRoom()
    }

    /// Moves to `target`, unless it would collapse a zone while NookBar's items are not placed and in order, or the
    /// lengths on this display have run out (R3, R9).
    private func change(to target: ZoneVisibility, cause: Cause, animated: Bool = false, display: DisplayKey? = nil) {
        guard isPlaced else { return }
        // While a run holds every zone shown, the change waits for its end (D9).
        if arrangingHolds > 0 {
            chosen = target
            heldChange = (target, cause, display)
            return
        }
        let old = visibility
        let byUser = cause == .click || cause == .settings
        if byUser {
            // The user's own change wins over an auto-collapse still checking the display, and over its hold (R9).
            autoCollapseCheck?.cancel()
            autoCollapseCheck = nil
            if !showsHiddenWithRoom {
                roomHold = false
            } else if old.isShown(.hidden), !target.isShown(.hidden) {
                // R3 of SPEC-FURL-2026-11-20-003: collapsing Hidden ends the hold on the display in use. A change that
                // only opens zones, or collapses Always hidden alone, keeps it (review F10 of the spec review).
                roomOverride = true
                roomHold = false
                roomPending = false
                roomCheck?.cancel()
                roomCheck = nil
            }
            // A collapse the user asks for ends every lease (R4.d).
            if Self.collapses(from: old, to: target) {
                let hadRuleLeases = !ruleLeases.isEmpty
                leases.removeAll()
                ruleLeases.removeAll()
                if hadRuleLeases {
                    onRuleLeasesCleared?()
                }
            }
        }
        // Zones a delegated click holds stay shown whatever else asks (R4.e).
        let shown = withLeases(target)
        var waits = false
        if Self.collapses(from: old, to: shown) {
            switch mayCollapse() {
            case .now:
                break
            case .refused:
                return
            case .afterTheChange:
                waits = true
            }
            if byUser {
                uncleanStart = false
            }
        }
        chosen = target
        // HIDE-09 (R3, R4): the zones become the record of the display that triggered the change, whose auto-collapse
        // choice applies from now on.
        if let display {
            displayRecords.setZones(target, for: display)
            triggerDisplay = display
        }
        let opening =
            (!old.isShown(.hidden) && shown.isShown(.hidden))
            || (!old.isShown(.alwaysHidden) && shown.isShown(.alwaysHidden))
        if byUser, opening {
            userOpened = true
        }
        if target == .collapsed {
            userOpened = false
        }
        // While a zone the user opened still shows, each of the user's changes starts the delay again (R6).
        if byUser, userOpened, autoCollapses(for: triggerDisplay) {
            collapser.start(after: .seconds(store.settings.menuBar.autoCollapseDelay))
        } else if target == .collapsed || byUser {
            collapser.cancel()
        }
        // The choice stands; the zones go there once the change under way is checked, with the zones leases hold by
        // then (finding 31).
        if waits {
            startAfresh(for: cause)
            waitingCollapse = cause
            return
        }
        guard shown != old else { return }
        move(to: shown, cause: cause, animated: animated, display: display)
    }

    /// Whether going from `old` to `new` collapses a zone.
    private static func collapses(from old: ZoneVisibility, to new: ZoneVisibility) -> Bool {
        (old.isShown(.hidden) && !new.isShown(.hidden)) || (old.isShown(.alwaysHidden) && !new.isShown(.alwaysHidden))
    }

    /// Whether a zone may collapse now: the lengths on this display have not run out, and NookBar's items are placed and
    /// in order; otherwise the problem is flagged and every zone shows (R3, R9). While a change runs, macOS may still be
    /// sliding NookBar's windows: frames out of order or unplaced then flag nothing, and the collapse waits for that
    /// change's check, unless a problem already stands (finding 31).
    private func mayCollapse() -> CollapseAnswer {
        guard !lengths.isExhausted(forWidth: collapsedPair.servingWidth(windows: mainDisplayWidth)) else {
            return .refused
        }
        let placement = check().placement
        // Items that read wrong under a held button wait for its release, as a move does: the collapse waits with them
        // (R3.d of SPEC-FURL-2026-11-19-001, review W2).
        if placement != .inOrder, !isChanging, waitsForButton() {
            waitForButtonRelease()
            return problem == nil ? .afterTheChange : .refused
        }
        switch placement {
        case .placing:
            if isChanging {
                return problem == nil ? .afterTheChange : .refused
            }
            // R2.d of SPEC-FURL-2026-11-21-001: a bar that dropped the pair set for another display reads it as not
            // placed; that display's pair comes first.
            if problem == nil, relengthIfMoved() {
                return .afterTheChange
            }
            flag(.notPlaced)
            return .refused
        case .missing(let control):
            flag(.missing(control))
            return .refused
        case .outOfOrder:
            if isChanging {
                return problem == nil ? .afterTheChange : .refused
            }
            // A problem already standing refuses at once. Otherwise macOS may still be moving NookBar's windows, as it
            // does when another display's menu bar becomes the active one: the collapse is the user's choice and waits
            // for a second look, and only a second reading out of order shows every zone (R5 of
            // SPEC-FURL-2026-11-19-005, HIDE-23, findings 31 and 37).
            guard problem == nil else {
                flag(.outOfOrder, since: .collapse)
                return .refused
            }
            if !relengthIfMoved() {
                lookAgainAtOrder(since: .collapse)
            }
            return .afterTheChange
        case .inOrder:
            clearOrderProblem()
            return .now
        }
    }

    /// Makes the collapse that waited for the change under way, now that its check found NookBar's items in order: the
    /// zones go to the ones chosen, with the zones leases hold now, through the checks of any collapse.
    private func makeWaitingCollapse() {
        guard let cause = waitingCollapse else { return }
        // A recovery waits, as an auto-collapse does, while a menu is open or the pointer is in the menu bar, so that an
        // item whose menu is open never slides out of view under it (R3.f of SPEC-FURL-2026-11-19-003, review F27).
        if cause == .recovered,
            case .wait(let retry) = AutoCollapse.decide(
                pointerInMenuBar: pointerInMenuBar(), menuOpen: windows.isMenuOpen, pinned: false)
        {
            waitForRecovery(after: retry)
            return
        }
        waitingCollapse = nil
        let before = visibility
        returnToChosen(cause: cause)
        // R3 of SPEC-FURL-2026-11-19-003: one recovery in an episode, and a zone the user opened collapses on its own
        // again after the delay, as after a run of arranging.
        guard cause == .recovered, visibility != before else { return }
        recoveredInEpisode = true
        if userOpened, autoCollapses(for: triggerDisplay), visibility != .collapsed {
            collapser.start(after: .seconds(store.settings.menuBar.autoCollapseDelay))
        }
    }

    /// The user's own change, the launch's restore or a display's record starts afresh (R1.d, R3.d of
    /// SPEC-FURL-2026-11-19-003), also when it waits for a check (review F33 of SPEC-FURL-2026-11-19-005); NookBar's
    /// own changes never do.
    private func startAfresh(for cause: Cause) {
        switch cause {
        case .click, .settings, .restore, .display:
            relengthsInARow = 0
            recoveredInEpisode = false
        case .autoCollapse, .safety, .arranging, .lease, .relength, .recovered, .room:
            break
        }
    }

    private func move(to target: ZoneVisibility, cause: Cause, animated: Bool = false, display: DisplayKey? = nil) {
        startAfresh(for: cause)
        changeCause = cause
        announceShown = target == .allShown && (cause == .click || cause == .settings)
        visibility = target
        onVisibilityChange?(target)
        onEvent?(
            .changed(
                target, cause: cause, lengths: collapsedPair, width: mainDisplayWidth,
                display: DisplayPosition.of(display, in: displays()),
                windows: DisplayPosition.of(iconDisplay(), in: displays())))
        beginChange()
        apply(target, animated: animated) { [weak self] in
            self?.settle()
        }
    }

    /// A change starts. The check still pending for the change before it, and a second look at the order, would read
    /// windows this change moves, so both are dropped, with a collapse that waited for that change; this change makes
    /// its own check once the bar has settled (finding 31).
    private func beginChange() {
        isChanging = true
        placingRetry?.cancel()
        placingRetry = nil
        settling?.cancel()
        settling = nil
        orderCheck?.cancel()
        orderCheck = nil
        marginTrimLook?.cancel()
        marginTrimLook = nil
        orderSite = nil
        lookFinishesChange = false
        waitingCollapse = nil
        recoveryWait?.cancel()
        recoveryWait = nil
    }

    /// Shows every zone because NookBar's items cannot be trusted to hide the right ones (R3, R9). Items out of order
    /// are logged first with the check that read them so first, `site` when no earlier check did (R6 of
    /// SPEC-FURL-2026-11-19-005).
    private func flag(_ newProblem: Problem, since site: OrderCheck? = nil) {
        waitingCollapse = nil
        lookFinishesChange = false
        let first = orderSite ?? site
        orderSite = nil
        if problem != newProblem {
            problem = newProblem
            askedReadingForOrder = false
            if newProblem == .outOfOrder, let first {
                onEvent?(.judged(since: first, windowsWidth: icon.screenWidth, appliedWidth: appliedWidth))
            }
            onEvent?(.problem(newProblem))
            if newProblem == .outOfOrder {
                onEvent?(.seen(items.mapValues(\.controlFrame)))
            }
        }
        collapser.cancel()
        if visibility != .allShown {
            move(to: .allShown, cause: .safety)
        }
        askReadingForOrder()
    }

    /// Asks once in each episode of NookBar's items out of order for a reading with every zone shown, once every zone
    /// shows, so that `LayoutController` can put the items back in order (R1 of SPEC-FURL-2026-11-19-001). The launch's
    /// restore, a refused collapse or a second look can find them out of order while every zone already shows, which no
    /// change of the zones announces; a safety show asks once its check has run.
    private func askReadingForOrder() {
        // A run of arranging holds the zones, and LayoutController takes no reading meanwhile: the ask waits for its end
        // (R1.e, review W4).
        guard problem == .outOfOrder, everyZoneShown, arrangingHolds == 0, !askedReadingForOrder else { return }
        askedReadingForOrder = true
        onEveryZoneShown?()
    }

    /// A check found NookBar's items right again: the zones NookBar showed for them go back to the user's choice once
    /// nothing else waits, once in an episode (R3 of SPEC-FURL-2026-11-19-003).
    private func clearOrderProblem() {
        orderSite = nil
        switch problem {
        case .outOfOrder, .missing, .notPlaced:
            problem = nil
            if waitingCollapse == nil, !recoveredInEpisode {
                waitingCollapse = .recovered
            }
        case .lengthsExhausted, nil:
            break
        }
    }

    private var marginTrimActive: Bool {
        marginTrimmer.isAvailable && !marginTrimDisabled
    }

    private func needsStateRefresh(for target: ZoneVisibility) -> Bool {
        let wanted = layoutStates(for: target)
        return wanted.contains { control, state in
            guard let item = items[control] else { return false }
            return item.length != state.length || item.isTrimmed != state.trimmed
        }
    }

    private func layoutStates(for target: ZoneVisibility, width: Double? = nil) -> [ControlItem: ControlState] {
        let pair = pair(for: width)
        return ZoneLayout.states(
            visibility: target, collapsed: pair,
            lines: store.settings.menuBar.dividerLines,
            alwaysHiddenHasItems: alwaysHiddenHasItems, alwaysHiddenEmpty: alwaysHiddenEmpty,
            gap: store.settings.menuBar.dividerGap, fillerLength: fillerLength(for: target, pair: pair),
            trimMargins: marginTrimActive, untrimmedControls: arrangingHolds > 0 ? untrimmedControls : [])
    }

    /// The Hidden zone's filler for `target` (R2 to R4 of SPEC-FURL-2026-11-24-004): 0 pt unless Hidden is collapsed,
    /// the filler is in place against the hidden extension, macOS has not dropped it this session, and NookBar's
    /// windows are on the widest of displays that differ in width. A zone that collapses now takes the length for where
    /// the icon is; one that stays collapsed keeps its length while the divider's start stays within the band.
    ///
    /// A window that is not drawn says nothing new. Mission Control covers NookBar's windows and leaves the menu bar on
    /// screen (finding 35), and a bar draws no item it has no room for: with the icon covered, or the filler itself
    /// not drawn on the widest display, a zone that stays collapsed keeps the length it has, so the filler never goes
    /// to 0 pt and back for a swipe into Mission Control. A filler that is drawn tells its place: a bar lays its items
    /// out from the right, so one drawn beside an extension that is not sits right of it, out of place, and gets 0 pt.
    private func fillerLength(for target: ZoneVisibility, pair: CollapsedPair) -> Double {
        guard !target.isShown(.hidden), !fillerOff, let filler = items[.hiddenFiller] else { return 0 }
        let staysCollapsed = (items[.hiddenDivider]?.length ?? 0) > DividerLength.lined
        let kept = staysCollapsed ? filler.length : 0
        guard let icon = items[.icon]?.controlFrame, icon.drawn, icon.visible else { return kept }
        // On a display narrower than the widest, with one display or with displays of one width, there is no rule.
        guard HiddenFiller.dividerStart(icon: icon.frame, displays: connectedDisplays, pair: pair, filler: 0) != nil
        else { return 0 }
        let frames = ownFrames
        guard let fillerFrame = frames[.hiddenFiller], fillerFrame.drawn, fillerFrame.visible else { return kept }
        guard ControlCheck.fillerInPlace(frames) else { return 0 }
        return staysCollapsed
            ? HiddenFiller.next(current: filler.length, icon: icon.frame, displays: connectedDisplays, pair: pair)
            : HiddenFiller.length(icon: icon.frame, displays: connectedDisplays, pair: pair)
    }

    /// Says in the log that the filler takes `length`, when that is a length it does not have yet (R2.f).
    private func noteFiller(_ length: Double) {
        guard length > 0, let filler = items[.hiddenFiller], filler.length != length,
            let icon = items[.icon]?.controlFrame
        else { return }
        onEvent?(.fillerSet(length: length, iconX: HiddenFiller.iconX(icon.frame, displays: connectedDisplays)))
    }

    /// Looks at the filler once NookBar's windows have been still for the settle time, each move starting the wait
    /// again. macOS moves the windows one after another (finding 31): read in the middle of that, the filler is neither
    /// against the extension nor clear of it, so only a still bar says whether it was dropped or where the icon now is.
    private func lookAtFiller() {
        guard !visibility.isShown(.hidden), items[.hiddenFiller] != nil else { return }
        fillerLook?.cancel()
        let sleep = sleep
        let settleTime = settleTime
        fillerLook = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: settleTime)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.fillerLook = nil
            guard self.isPlaced, !self.isChanging, !self.animation.isRunning else { return }
            let report = self.check()
            // A drop of the pair's own is the next change's to handle, lengths and all.
            guard report.placement == .inOrder, report.dropped == nil else { return }
            self.tendFiller(report)
        }
    }

    /// After a check on a still bar that read NookBar's items in order: turns a dropped filler off for the session, and
    /// gives the filler the length its place and the icon's now ask for (R3, R4.c). The filler sits left of the hidden
    /// extension, so a change of its length moves neither that item nor the icon.
    private func tendFiller(_ report: ControlCheck.Report) {
        guard !visibility.isShown(.hidden), let filler = items[.hiddenFiller] else { return }
        if report.fillerDropped, !fillerOff {
            fillerOff = true
            onEvent?(.fillerOff)
        }
        let wanted = fillerLength(for: visibility, pair: appliedPair ?? collapsedPair)
        guard wanted != filler.length else { return }
        noteFiller(wanted)
        filler.setTrimmed(false)
        filler.length = wanted
        onPressShieldFactsChange?()
    }

    /// Non-blocking look at trimmed control windows after `apply` sets them without going through `settle()`, as at
    /// launch or when a setting changes (`SPEC-FURL-2026-11-24-005` R1.c).
    private func lookAtMarginTrim() {
        guard marginTrimActive else { return }
        marginTrimLook?.cancel()
        let sleep = sleep
        let settleTime = settleTime
        marginTrimLook = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: settleTime)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.marginTrimLook = nil
            guard self.isPlaced, !self.isChanging, !self.animation.isRunning else { return }
            _ = self.verifyMarginTrim()
        }
    }

    /// If any placed, drawn trimmed control item still carries AppKit's outer margin (`width > length + 2 pt`), turns
    /// margin trimming off for the session, logs `ZoneEvent.marginTrimOff` once, and reapplies untrimmed states at
    /// once (`SPEC-FURL-2026-11-24-005` R1.c).
    @discardableResult
    private func verifyMarginTrim() -> Bool {
        guard marginTrimActive else { return false }
        let keptMargin = items.contains { control, item in
            guard control != .icon, item.isTrimmed else { return false }
            let seen = item.controlFrame
            guard seen.visible, seen.drawn, seen.frame.minX != 0 else { return false }
            return seen.frame.width > item.length + ControlCheck.tolerance
        }
        guard keptMargin else { return false }
        marginTrimDisabled = true
        onEvent?(.marginTrimOff)
        apply(visibility, animated: false)
        onPressShieldFactsChange?()
        return true
    }

    /// Sets each divider and extension to its length for `target` (R3, R11), takes off at once the lines `target` does
    /// not draw, and draws the others (R4): at once when nothing will settle, as for a setting, a reading or the launch;
    /// else once the check after the change has run on a still bar, since macOS may still be sliding a divider's window
    /// into place when the lengths are set (finding 31). It never turns an item off or on: while trimmed, an unmarked
    /// shown item sits at 1 pt with 0 pt outer margin; untrimmed, an extension and the filler wait at 0 pt, and an item
    /// the user turned off stays off.
    private func apply(_ target: ZoneVisibility, animated: Bool, completion: (() -> Void)? = nil) {
        if let width = icon.screenWidth {
            lastWidth = width
        }
        let width = mainDisplayWidth
        appliedWidth = width
        appliedPair = pair(for: width)
        let states = layoutStates(for: target, width: width)
        noteFiller(states[.hiddenFiller]?.length ?? 0)
        pendingAlwaysHiddenRefresh = false
        placingRetry?.cancel()
        placingRetry = nil
        placingRetries = 0
        pendingLines = nil
        marginTrimLook?.cancel()
        marginTrimLook = nil
        var changes: [(item: any StatusItemHosting, state: ControlState)] = []
        for control in ControlItem.allCases {
            guard let state = states[control], let item = items[control] else { continue }
            if state.line == nil {
                item.setLine(nil)
            }
            if !state.trimmed {
                // Untrim before setting 0 pt or running the spring so no step ever makes a 0 pt window (R1, R3).
                item.setTrimmed(false)
            }
            changes.append((item: item, state: state))
        }
        let finish = { [weak self] in
            guard let self else { return }
            for change in changes where change.state.trimmed {
                change.item.setTrimmed(true)
            }
            if let completion {
                pendingLines = states
                completion()
            } else {
                drawLines(states)
                if states.values.contains(where: \.trimmed) {
                    lookAtMarginTrim()
                }
            }
        }
        if animated {
            animation.run(changes.map { (item: $0.item, length: $0.state.length) }, completion: finish)
        } else {
            animation.cancel()
            for change in changes where change.item.length != change.state.length {
                change.item.length = change.state.length
            }
            lengthFrames += 1
            finish()
        }
    }

    /// Checks the outcome once the menu bar has settled.
    private func settle() {
        settling?.cancel()
        let sleep = sleep
        let settleTime = settleTime
        settling = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: settleTime)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.afterChange()
        }
    }

    /// Lowers the length when macOS dropped a long item, stops hiding when the order went wrong, and notes the icon
    /// without room and Hidden items that may still show (R3, R9). The bar has been still since the change, so its lines
    /// are drawn whatever the check finds, unless a flag starts another change; a collapse that waited for this change
    /// is made once the check finds the items in order (finding 31).
    private func retryPlacingIfNeeded() {
        guard placingRetries < Self.placingRetryLimit else {
            placingRetries = 0
            isChanging = false
            flag(.notPlaced)
            if !isChanging {
                drawPendingLines()
            }
            return
        }
        placingRetries += 1
        let target = visibility
        let sleep = sleep
        placingRetry = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: Self.placingRetryDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.isChanging, self.visibility == target else { return }
            self.afterChange()
        }
    }

    private func afterChange() {
        placingRetry?.cancel()
        placingRetry = nil
        let report = check()
        if report.placement != .placing {
            placingRetries = 0
        }
        switch report.placement {
        case .placing:
            // R2.d of SPEC-FURL-2026-11-21-001: the windows' display changed under the change, as its bar dropped the pair.
            if relengthIfMoved() {
                return
            }
            retryPlacingIfNeeded()
            return
        case .missing(let control):
            isChanging = false
            // A change that settles under a held button is judged once it is released (R3.d, review W2).
            if waitsForButton() {
                waitForButtonRelease()
                return
            }
            flag(.missing(control))
            if !isChanging {
                drawPendingLines()
            }
            return
        case .outOfOrder:
            if relengthIfMoved() {
                return
            }
            isChanging = false
            if waitsForButton() {
                waitForButtonRelease()
                return
            }
            // Every change's own check takes a second look before every zone shows: macOS moves NookBar's windows one
            // after another (finding 31), and to another display's menu bar with no display change (finding 37). A
            // problem already standing is flagged at once, as before (R1 of SPEC-FURL-2026-11-19-003, R5 of
            // SPEC-FURL-2026-11-19-005).
            if problem == nil {
                lookFinishesChange = true
                lookAgainAtOrder(since: .afterChange)
                return
            }
            flag(.outOfOrder, since: .afterChange)
            if !isChanging {
                drawPendingLines()
            }
            return
        case .inOrder:
            if relengthIfMoved() {
                return
            }
            isChanging = false
            noteDisplayInUse()
            clearOrderProblem()
        }
        if finishCheck(report) {
            makeWaitingCollapse()
            applyRoomIfPending()
        }
    }

    /// The rest of a change's check once it reads NookBar's items in order: a drop's lower length, the icon's room, the
    /// notices, a pending refresh for Always hidden, the lines, the announcement of every zone shown and the collapse's
    /// outcome. False when it started another change instead. A second look that a change's check asked for runs it too,
    /// once (review F31 of SPEC-FURL-2026-11-19-005).
    private func finishCheck(_ report: ControlCheck.Report) -> Bool {
        if let dropped = report.dropped {
            // R2 of SPEC-FURL-2026-11-19-003, R3 of SPEC-FURL-2026-11-20-001: a drop lowers the length of the width
            // serving the display the lengths were set on; the line names the item that width gives the pair (D3 of
            // SPEC-FURL-2026-11-22-002).
            let width = servingWidth
            if lengths.noteDropped(forWidth: width) {
                onEvent?(.dropped(dropped, next: pair(for: appliedWidth).length(servingWidth: width)))
                isChanging = true
                apply(visibility, animated: false) { [weak self] in
                    self?.settle()
                }
            } else {
                onEvent?(.dropped(dropped, next: nil))
                flag(.lengthsExhausted)
            }
            return false
        }
        noteIconRoom(report.iconWithoutRoom)
        hiddenMayShow = report.hiddenMayShow
        tendFiller(report)
        verifyMarginTrim()
        if pendingAlwaysHiddenRefresh {
            pendingAlwaysHiddenRefresh = false
            let refreshed = layoutStates(for: visibility)
            if refreshed.contains(where: { control, state in
                guard let item = items[control] else { return false }
                return item.length != state.length || item.isTrimmed != state.trimmed
            }) {
                pendingLines = nil
                beginChange()
                apply(visibility, animated: false) { [weak self] in
                    self?.settle()
                }
                return false
            }
            pendingLines = refreshed
        }
        drawPendingLines()
        if announceShown, visibility == .allShown {
            announceShown = false
            onEveryZoneShown?()
        }
        if !visibility.isShown(.hidden),
            let event = Self.collapsedEvent(
                frames: items.mapValues(\.controlFrame), lengths: items.mapValues(\.length),
                setAside: report.setAside.first { $0.zone == .hidden })
        {
            onEvent?(event)
        }
        return true
    }

    /// The collapse's outcome for the hidden pair: the right item is the one drawn nearest the icon, and the left one
    /// should no longer fit. A long item a narrower bar keeps at its old place, `setAside`, is left out of both (R2 of
    /// SPEC-FURL-2026-11-20-001); nil without the icon's frame.
    static func collapsedEvent(
        frames: [ControlItem: ControlFrame], lengths: [ControlItem: Double], setAside: ControlItem?
    ) -> ZoneEvent? {
        guard let icon = frames[.icon] else { return nil }
        let pair = [ControlItem.hiddenDivider, .hiddenExtension].filter { $0 != setAside }
            .compactMap { control in frames[control].map { (control, $0) } }
        let drawn = pair.filter(\.1.drawn)
        let right = drawn.max { $0.1.frame.minX < $1.1.frame.minX }
        // The length the line names: the right item's, else the item left in the pair, else the extension's (D5).
        let named = right?.0 ?? (setAside == nil ? .hiddenExtension : pair.first?.0 ?? .hiddenExtension)
        // The filler is NookBar's own: with it alone between that item and the icon, nothing of another app's is there
        // (SPEC-FURL-2026-11-24-004), as when macOS put the extension left of its divider.
        let againstIcon =
            right.map { item in
                let tolerance = ControlCheck.tolerance
                if abs(item.1.frame.maxX - icon.frame.minX) <= tolerance { return true }
                guard let filler = frames[.hiddenFiller], filler.drawn, filler.visible else { return false }
                return abs(item.1.frame.maxX - filler.frame.minX) <= tolerance
                    && abs(filler.frame.maxX - icon.frame.minX) <= tolerance
            } ?? false
        return .collapsed(
            rightAgainstIcon: againstIcon,
            leftOutOfView: setAside == nil ? drawn.count < pair.count : drawn.isEmpty,
            length: lengths[named] ?? 0, setAside: setAside)
    }

    /// An item moved or was covered: a ⌘-drag that broke the order, or an item turned off, stops hiding (R9). macOS moves
    /// NookBar's windows one after another, so a reading out of order counts only once a second look finds the same
    /// (finding 31).
    private func itemChanged() {
        guard isPlaced, !isChanging, !animation.isRunning else { return }
        // A held mouse button may be the user's ⌘-drag in the bar, which moves NookBar's windows as the dragged item
        // passes them: NookBar judges them once it is released (R3 of SPEC-FURL-2026-11-19-001).
        if waitsForButton() {
            waitForButtonRelease()
            return
        }
        let report = check()
        switch report.placement {
        case .placing:
            // R2.d of SPEC-FURL-2026-11-21-001: the pair set for another display may read as not placed on this one.
            _ = relengthIfMoved()
            return
        case .missing(let control):
            dropOrderCheck()
            flag(.missing(control))
            // A settled check that waited for a held button left its lines to draw (review F23).
            if !isChanging {
                drawPendingLines()
            }
        case .outOfOrder:
            if relengthIfMoved() {
                return
            }
            lookAgainAtOrder(since: .itemMove)
        case .inOrder:
            if relengthIfMoved() {
                return
            }
            // R1 of SPEC-FURL-2026-11-20-003: before a recovery or a waiting collapse, so that they take the hold.
            noteDisplayInUse()
            dropOrderCheck()
            clearOrderProblem()
            // The window moves macOS finishes usually read in order here first, and drop the second look a change's
            // check asked for: the rest of that check runs here then (review F31).
            if lookFinishesChange {
                lookFinishesChange = false
                guard finishCheck(report) else { return }
                restoreIfReady()
                makeWaitingCollapse()
                applyRoomIfPending()
                return
            }
            noteIconRoom(report.iconWithoutRoom)
            lookAtFiller()
            drawPendingLines()
            restoreIfReady()
            makeWaitingCollapse()
            applyRoomIfPending()
        }
    }

    /// Looks at the order again once NookBar's windows have been still for the settle time, each move out of order
    /// starting the wait again, and stops hiding only if they are still out of order then (finding 31). `site` read them
    /// out of order, and counts unless an earlier check did (R6 of SPEC-FURL-2026-11-19-005).
    private func lookAgainAtOrder(since site: OrderCheck) {
        if orderSite == nil {
            orderSite = site
        }
        orderCheck?.cancel()
        let sleep = sleep
        let settleTime = settleTime
        orderCheck = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: settleTime)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.orderCheck = nil
            guard self.isPlaced, !self.isChanging, !self.animation.isRunning else { return }
            if self.waitsForButton() {
                self.waitForButtonRelease()
                return
            }
            let report = self.check()
            switch report.placement {
            case .outOfOrder:
                if self.relengthIfMoved() {
                    return
                }
                self.flag(.outOfOrder)
                if !self.isChanging {
                    self.drawPendingLines()
                }
            case .inOrder:
                if self.relengthIfMoved() {
                    return
                }
                self.noteDisplayInUse()
                self.clearOrderProblem()
                // A change's check that asked for this look ends here (review F31).
                if self.lookFinishesChange {
                    self.lookFinishesChange = false
                    if self.finishCheck(report) {
                        self.makeWaitingCollapse()
                        self.applyRoomIfPending()
                    }
                    return
                }
                self.drawPendingLines()
                self.makeWaitingCollapse()
                self.applyRoomIfPending()
            case .missing(let control):
                // A collapse that waits for this look ends as a refused one does, never hanging (R5.e of
                // SPEC-FURL-2026-11-19-005); with none waiting, a move of the items says more.
                if self.waitingCollapse != nil {
                    self.flag(.missing(control))
                } else {
                    self.endLook()
                }
            case .placing:
                if self.relengthIfMoved() {
                    return
                }
                if self.waitingCollapse != nil {
                    self.flag(.notPlaced)
                } else {
                    self.endLook()
                }
            }
        }
    }

    /// Whether NookBar puts off judging its items for a held mouse button: while one reads held and the looks waited for
    /// it have not reached `buttonWaitLooks` (R3 of SPEC-FURL-2026-11-19-001).
    private func waitsForButton() -> Bool {
        guard mouseButtonDown() else {
            buttonWaitLooksUsed = 0
            return false
        }
        return buttonWaitLooksUsed < Self.buttonWaitLooks
    }

    /// Looks at NookBar's items again as a move of their windows does, once no mouse button is held, a settle time at a
    /// time, and once the looks waited reach `buttonWaitLooks` whatever the button reads (R3 of
    /// SPEC-FURL-2026-11-19-001). It takes the place of the second look at the order, so a change of the zones drops it
    /// as it drops that one; a restart keeps the looks already waited (review W1).
    private func waitForButtonRelease() {
        orderCheck?.cancel()
        let sleep = sleep
        let settleTime = settleTime
        orderCheck = Task { @MainActor [weak self] in
            while true {
                do {
                    try await pause(sleep, for: settleTime)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.buttonWaitLooksUsed += 1
                if !self.waitsForButton() {
                    self.orderCheck = nil
                    self.itemChanged()
                    return
                }
            }
        }
    }

    /// NookBar's windows sit on a display of another width than the lengths were set for, as when macOS moves them to
    /// the other display's menu bar with no display change (finding 37): the same zones get that width's lengths before
    /// the order or a drop is judged (R1 of SPEC-FURL-2026-11-19-003). With every zone shown the lengths are the same at
    /// both widths, so only the width is kept. After `relengthLimit` re-lengths in a row that still find another width,
    /// the check judges as it did before. True when a re-length started.
    private func relengthIfMoved() -> Bool {
        if let width = icon.screenWidth {
            lastWidth = width
        }
        let width = mainDisplayWidth
        guard let applied = appliedWidth, width.rounded() != applied.rounded() else {
            relengthsInARow = 0
            return false
        }
        guard layoutStates(for: visibility, width: width) != layoutStates(for: visibility, width: applied) else {
            appliedWidth = width
            appliedPair = pair(for: width)
            relengthsInARow = 0
            return false
        }
        guard relengthsInARow < Self.relengthLimit else { return false }
        relengthsInARow += 1
        let waiting = waitingCollapse
        move(to: visibility, cause: .relength)
        waitingCollapse = waiting
        return true
    }

    private func dropOrderCheck() {
        orderCheck?.cancel()
        orderCheck = nil
    }

    /// A second look that found an item missing or unplaced with nothing waiting ends its episode, so that the next
    /// one names its own first check (review F32 of SPEC-FURL-2026-11-19-005).
    private func endLook() {
        orderSite = nil
        lookFinishesChange = false
    }

    /// Draws the line of each divider whose state has one (R4): solid for Hidden, dashed for Always hidden with items;
    /// `apply` took off the others when it set the lengths these states go with.
    private func drawLines(_ states: [ControlItem: ControlState]) {
        for control in ControlItem.allCases {
            guard let line = states[control]?.line, let item = items[control] else { continue }
            item.setLine(line)
        }
    }

    /// Draws the lines of the last change once its check has run on a still bar (finding 31).
    private func drawPendingLines() {
        guard let states = pendingLines else { return }
        pendingLines = nil
        drawLines(states)
    }

    private func check() -> ControlCheck.Report {
        ControlCheck.check(items.mapValues(\.controlFrame), visibility: visibility, expecting: expectation())
    }

    /// What the check expects with an uneven pair applied: the lengths set, and whether NookBar's windows are on a
    /// display narrower than the widest (R2 of SPEC-FURL-2026-11-20-001 and of SPEC-FURL-2026-11-22-002); nil with an
    /// even pair, as before.
    private func expectation() -> ControlCheck.Expectation? {
        guard let pair = appliedPair, pair.isUneven else { return nil }
        let narrowerBar = icon.screenWidth.map { $0.rounded() < pair.widestWidth.rounded() } ?? false
        return ControlCheck.Expectation(lengths: items.mapValues(\.length), narrowerBar: narrowerBar)
    }

    /// The width a drop lowers and a refusal reads (R3 of SPEC-FURL-2026-11-20-001): the width serving the display
    /// NookBar's windows are on, which is that display's width with fewer than two displays connected.
    private var servingWidth: Double {
        (appliedPair ?? collapsedPair).servingWidth(windows: appliedWidth ?? mainDisplayWidth)
    }

    /// How long the icon stays undrawn, with the main menu bar on screen, before NookBar says it has no room: on a switch
    /// to a full-screen app's Space the icon stops being drawn a moment before the Window Server takes the menu bar off
    /// screen (finding 28).
    static let iconRoomDelay = Duration.seconds(1)

    /// An icon that is on but not drawn has no room only while the main display's menu bar is on screen: a full-screen
    /// app or a hidden menu bar covers it too (finding 10). Room comes back at once; no room only once a second look,
    /// `iconRoomDelay` later, finds the same (finding 28). Mission Control covers the icon while the menu bar stays on
    /// screen, so no look counts while it is open, and the second look starts again once it has closed: WindowManager's
    /// windows go up to 0.5 s after Mission Control, and the icon is drawn again only then. What the icon showed before
    /// Mission Control opened stays meanwhile (finding 35, T4 of SPEC-FURL-2026-11-13-002).
    private func noteIconRoom(_ notDrawn: Bool) {
        guard notDrawn, windows.mainMenuBarOnScreen else {
            iconRoomCheck?.cancel()
            iconRoomCheck = nil
            setIconWithoutRoom(false)
            return
        }
        guard !iconWithoutRoom, iconRoomCheck == nil else { return }
        let sleep = sleep
        iconRoomCheck = Task { @MainActor [weak self] in
            // The looks still to come before NookBar decides: one, finding 28's second look, or two again after any
            // look that finds Mission Control open.
            var looksToGo = 1
            while looksToGo > 0 {
                do {
                    try await pause(sleep, for: Self.iconRoomDelay)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                looksToGo = self.missionControlOpen() ? 2 : looksToGo - 1
            }
            guard let self else { return }
            self.iconRoomCheck = nil
            let report = self.check()
            self.setIconWithoutRoom(
                report.placement == .inOrder && report.iconWithoutRoom && self.windows.mainMenuBarOnScreen)
        }
    }

    private func setIconWithoutRoom(_ withoutRoom: Bool) {
        guard withoutRoom != iconWithoutRoom else { return }
        iconWithoutRoom = withoutRoom
        // Where the icon's window is, so that an owner check with two displays can tell which display's menu bar
        // lacks the room (R4 of SPEC-FURL-2026-11-13-004).
        let place = withoutRoom ? items[.icon] : nil
        onEvent?(
            .iconWithoutRoom(
                withoutRoom, x: place?.controlFrame.frame.minX, displayWidth: place?.screenWidth))
    }
}

extension ZonesController: ZoneHolding {}
extension ZonesController: LeaseHolding {}
extension ZonesController: ZoneClicking {}
extension ZonesController: RuleLeaseHolding {}
