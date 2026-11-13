import Foundation
import NookBarCore
import Observation

/// What Quick Search says above its rows (R3, R4.d).
public enum QuickSearchNotice: Equatable, Sendable {
    /// Accessibility is not allowed: no row, and Allow… asks for it (R4.d).
    case noAccessibility
    /// The last click was refused or failed, with the secondary bar's reason (R3).
    case click(ClickReason)
}

/// What Quick Search's window shows (R2, R4).
public struct QuickSearchContent: Equatable {
    public struct Row: Equatable {
        public var key: ItemKey
        public var name: String
        public var appName: String
        /// Nil while the layout is unsettled (R4.c).
        public var zone: Zone?
        /// The item's own shortcut as text, such as ⌃⌥M (R4.a).
        public var shortcut: String?
        /// The item's picture, kept in memory only; nil shows the app's icon (R4.b).
        public var picture: ItemPicture?

        public init(
            key: ItemKey, name: String, appName: String, zone: Zone?, shortcut: String? = nil,
            picture: ItemPicture? = nil
        ) {
            self.key = key
            self.name = name
            self.appName = appName
            self.zone = zone
            self.shortcut = shortcut
            self.picture = picture
        }
    }

    public var query: String
    public var rows: [Row]
    public var selection: Int?
    public var notice: QuickSearchNotice?
    /// Navigate the Menu Bar (SEARCH-07): the rows in the bar's order, ← and → move too, typing keeps the rows that
    /// match.
    public var navigation: Bool

    public init(
        query: String = "", rows: [Row] = [], selection: Int? = nil, notice: QuickSearchNotice? = nil,
        navigation: Bool = false
    ) {
        self.query = query
        self.rows = rows
        self.selection = selection
        self.notice = notice
        self.navigation = navigation
    }

    /// What the list says when it has no row: nothing matches the query, or nothing is there yet (R2.d).
    public var isEmptyForQuery: Bool {
        rows.isEmpty && notice == nil && !query.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// Quick Search's window: AppKit's `QuickSearchPanel` in the app, a recorder in tests.
@MainActor
public protocol QuickSearchPresenting: AnyObject {
    /// Shows `content` as the key window on `display`, without activating NookBar; again while shown, updates it.
    func present(_ content: QuickSearchContent, on display: DisplayMetrics)
    func dismiss()
    /// Whether the window is the key window now.
    var isKey: Bool { get }
    var onQuery: ((String) -> Void)? { get set }
    var onMove: ((Int) -> Void)? { get set }
    var onSelect: ((Int) -> Void)? { get set }
    /// Return (left) or ⌥Return (right), never while an input method composes (R3.e).
    var onActivate: ((ClickButton) -> Void)? { get set }
    var onAllowAccessibility: (() -> Void)? { get set }
    var onDismissRequest: ((QuickSearchController.CloseReason) -> Void)? { get set }
}

/// Quick Search (SEARCH-01 to SEARCH-04, SEARCH-11, R1–R4, D4): the rows, the query and its ranking, the selection,
/// the notice, and the click of a row through the secondary bar's `ClickDelegator` (D5). The query lives in memory
/// while the panel is open and is dropped when it closes; nothing here is logged but counts and case names.
@Observable
public final class QuickSearchController {
    public enum CloseReason: String, Sendable {
        case shortcut
        case escape
        case resignedKey = "resigned-key"
        case clicked
        case secondaryBar = "secondary-bar"
        case spaceChanged = "space-change"
        case displaysChanged = "display-change"
        case quit
        /// A widget whose action is Quick Search was clicked again (R2 of SPEC-FURL-2026-11-13-004).
        case widget
    }

    public private(set) var isOpen = false
    public private(set) var query = ""
    public private(set) var results: [SearchRow] = []
    public private(set) var selection: Int?
    public private(set) var notice: QuickSearchNotice?
    /// Open as Navigate the Menu Bar rather than as Quick Search (SEARCH-07, R3 of slice 14).
    public private(set) var isNavigating = false

    /// Called as the panel opens, so that the secondary bar closes (R1).
    @ObservationIgnored public var onOpen: (() -> Void)?
    /// Opened with this many rows, or closed for a reason: for the log, never the query or a name.
    @ObservationIgnored public var onEvent: ((QuickSearchEvent) -> Void)?
    /// Allow… for Accessibility, through `PermissionsModel` (ADR-FURL-2026-11-07-001).
    @ObservationIgnored public var onAllowAccessibility: (() -> Void)?

    @ObservationIgnored private let rows: () -> [SearchRow]
    @ObservationIgnored private let shortcut: (ItemKey) -> String?
    @ObservationIgnored private let pictures: () -> [ItemKey: ItemPicture]
    @ObservationIgnored private let accessibilityGranted: () -> Bool
    @ObservationIgnored private let isRunning: (String) -> Bool
    @ObservationIgnored private let delegator: ClickDelegator
    @ObservationIgnored private let display: () -> DisplayMetrics?
    @ObservationIgnored private let makePresenter: () -> any QuickSearchPresenting
    @ObservationIgnored private var presenter: (any QuickSearchPresenting)?
    /// The display the open panel is on.
    @ObservationIgnored private var shownOn: DisplayMetrics?

    public init(
        rows: @escaping () -> [SearchRow], shortcut: @escaping (ItemKey) -> String?,
        pictures: @escaping () -> [ItemKey: ItemPicture], accessibilityGranted: @escaping () -> Bool,
        isRunning: @escaping (String) -> Bool, delegator: ClickDelegator, display: @escaping () -> DisplayMetrics?,
        presenter: @escaping () -> any QuickSearchPresenting
    ) {
        self.rows = rows
        self.shortcut = shortcut
        self.pictures = pictures
        self.accessibilityGranted = accessibilityGranted
        self.isRunning = isRunning
        self.delegator = delegator
        self.display = display
        makePresenter = presenter
    }

    /// The shortcut's press, or a Quick Search widget's click with `widget`: opens the panel, or closes it while open
    /// with `reason` (R1; R2 of SPEC-FURL-2026-11-13-004).
    public func toggle(_ reason: CloseReason = .shortcut) {
        if isOpen {
            close(reason)
        } else {
            open()
        }
    }

    /// Navigate the Menu Bar's shortcut (SEARCH-07, R3 of slice 14): opens the panel with the items in the bar's order,
    /// the first one highlighted, or closes it while it is open that way.
    public func toggleNavigation() {
        if isOpen, isNavigating {
            close(.shortcut)
        } else {
            if isOpen {
                close(.shortcut)
            }
            isNavigating = true
            open()
            // With no display to show the panel on, the mode must not stay on for Quick Search's next open.
            if !isOpen {
                isNavigating = false
            }
        }
    }

    /// Opens the panel with an empty query, as the key window on the display under the pointer; `notice` says why a
    /// click did not happen.
    public func open(notice: QuickSearchNotice? = nil) {
        let opening = !isOpen
        // The display under the pointer as the panel opens; it stays there until it closes (R1).
        guard let display = opening ? display() : shownOn ?? display() else { return }
        onOpen?()
        isOpen = true
        shownOn = display
        if opening {
            query = ""
        }
        self.notice = notice ?? (accessibilityGranted() ? nil : .noAccessibility)
        refresh()
        window().present(content, on: display)
        if opening {
            onEvent?(isNavigating ? .navigationOpened(rows: results.count) : .opened(rows: results.count))
        }
    }

    /// Closes the panel and drops the query (SEARCH-11).
    public func close(_ reason: CloseReason) {
        guard isOpen else { return }
        isOpen = false
        isNavigating = false
        shownOn = nil
        query = ""
        results = []
        selection = nil
        notice = nil
        presenter?.dismiss()
        onEvent?(.closed(reason))
    }

    /// The query as typed: the rows are ranked again and the first one selected (R2).
    public func setQuery(_ text: String) {
        guard isOpen else { return }
        query = text
        refresh()
        show()
    }

    /// ↑ (-1) or ↓ (+1), wrapping at either end (R3.a).
    public func move(by delta: Int) {
        guard isOpen, !results.isEmpty else { return }
        let current = selection ?? (delta > 0 ? -1 : results.count)
        selection = ((current + delta) % results.count + results.count) % results.count
        show()
    }

    /// A row the pointer picked.
    public func select(_ index: Int) {
        guard isOpen, results.indices.contains(index) else { return }
        selection = index
        show()
    }

    /// Return (left) or ⌥Return (right) on the selected row (R3.b, R3.c); nothing without a row (R3.d) or without
    /// Accessibility (R4.d).
    public func activate(_ button: ClickButton) async {
        guard isOpen, let selection, results.indices.contains(selection) else { return }
        guard accessibilityGranted() else {
            notice = .noAccessibility
            show()
            return
        }
        await click(results[selection], button: button)
    }

    /// Settings › Permissions, for an item's shortcut pressed without Accessibility (R6.d).
    @ObservationIgnored public var onNeedsAccessibility: (() -> Void)?

    /// An item's shortcut (R6): nothing while its app does not run (R6.b); without Accessibility nothing is clicked and
    /// Settings › Permissions opens (R6.d); otherwise its row's click, as Return would make it.
    public func pressItem(_ key: ItemKey) async {
        guard isRunning(key.bundleIdentifier) else { return }
        guard accessibilityGranted() else {
            onNeedsAccessibility?()
            return
        }
        await click(key, button: .left)
    }

    /// An item's own shortcut (R6): its row's click, as Return would make it; a key the last reading does not place
    /// opens Quick Search with the no-room notice.
    public func click(_ key: ItemKey, button: ClickButton) async {
        guard let row = rows().first(where: { $0.key == key }) else {
            open(notice: .click(.noRoom))
            return
        }
        await click(row, button: button)
    }

    /// The items an outside command may name (AUTO-05; R4 of slice 12): the rows, left to right, by key and name; nil
    /// without Accessibility, so that a script never reads an empty list as an empty bar.
    public func commandItems() -> [(key: ItemKey, name: String)]? {
        guard accessibilityGranted() else { return nil }
        return rows().map { (key: $0.key, name: $0.name) }
    }

    /// A click for an outside command (R2.b, R6 of slice 12): refused at once with its reason, posting nothing, or
    /// delegated as the panel's own; no panel opens either way, and a key the rows no longer hold gives nil.
    public func clickForCommand(_ key: ItemKey, button: ClickButton) async -> ClickResult? {
        guard let row = rows().first(where: { $0.key == key }) else { return nil }
        if let reason = delegator.refusal() {
            delegator.refuse(reason)
            return .refused(reason)
        }
        return await delegator.click(row.member, button: button)
    }

    /// Refused at once: the panel stays, or opens, with the reason (R3.f); otherwise the panel closes and the click is
    /// delegated, and one that failed after its lease opens Quick Search again with the reason (R3.g).
    private func click(_ row: SearchRow, button: ClickButton) async {
        if let reason = delegator.refusal() {
            delegator.refuse(reason)
            if isOpen {
                notice = .click(reason)
                show()
            } else {
                open(notice: .click(reason))
            }
            return
        }
        close(.clicked)
        switch await delegator.click(row.member, button: button) {
        case .clicked, .refused(.interrupted), .failed(.interrupted):
            break
        case .refused(let reason), .failed(let reason):
            open(notice: .click(reason))
        }
    }

    /// The panel's content now.
    public var content: QuickSearchContent {
        let pictures = pictures()
        return QuickSearchContent(
            query: query,
            rows: results.map { row in
                QuickSearchContent.Row(
                    key: row.key, name: row.name, appName: row.appName, zone: row.showsZone ? row.zone : nil,
                    shortcut: shortcut(row.key), picture: pictures[row.key])
            },
            selection: selection, notice: notice, navigation: isNavigating)
    }

    /// The rows ranked for the query; none without Accessibility (R4.d).
    private func refresh() {
        if notice == .noAccessibility {
            results = []
        } else if isNavigating {
            // The bar's order, kept while typing narrows it (R3.d).
            results = SearchMatch.filter(rows(), query: query)
        } else {
            results = SearchMatch.rank(rows(), query: query)
        }
        selection = results.isEmpty ? nil : 0
    }

    private func show() {
        guard isOpen, let display = shownOn ?? display() else { return }
        window().present(content, on: display)
    }

    private func window() -> any QuickSearchPresenting {
        if let presenter {
            return presenter
        }
        let made = makePresenter()
        made.onQuery = { [weak self] text in self?.setQuery(text) }
        made.onMove = { [weak self] delta in self?.move(by: delta) }
        made.onSelect = { [weak self] index in self?.select(index) }
        made.onActivate = { [weak self] button in
            Task { @MainActor in await self?.activate(button) }
        }
        made.onAllowAccessibility = { [weak self] in self?.onAllowAccessibility?() }
        made.onDismissRequest = { [weak self] reason in self?.close(reason) }
        presenter = made
        return made
    }

    /// Whether the panel is the key window, for the log of `make smoke` (R1.a).
    public var isKey: Bool {
        isOpen && (presenter?.isKey ?? false)
    }
}

/// What the log says about Quick Search: counts and case names only (SEARCH-11).
public enum QuickSearchEvent: Equatable, Sendable {
    case opened(rows: Int)
    /// Navigate the Menu Bar opened the panel (SEARCH-07, R3 of slice 14).
    case navigationOpened(rows: Int)
    case closed(QuickSearchController.CloseReason)

    public var logLine: String {
        switch self {
        case .opened(let rows): "Opened Quick Search with \(rows) items"
        case .navigationOpened(let rows): "Opened Navigate the Menu Bar with \(rows) items"
        case .closed(let reason): "Closed Quick Search (\(reason.rawValue))"
        }
    }
}
