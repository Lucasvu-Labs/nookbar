import AppKit
import NookBarCore

/// Quick Search's window (SEARCH-01, SEARCH-03, R1, R3, D4): a borderless, non-activating panel at the floating level that
/// becomes the key window without making NookBar the active app, on every Space and over full-screen apps. Its text
/// field takes the query; ↑, ↓, Return, ⌥Return and Escape come as the field editor's commands, which an input method
/// that composes never sends (R3.e); it closes when it stops being the key window.
public final class QuickSearchPanel: NSPanel, QuickSearchPresenting, NSWindowDelegate, NSTextFieldDelegate {
    /// The panel's width, its search field's height and its rows' height, in points (R1, Q14).
    public static let width = 560.0
    static let fieldHeight = 44.0
    static let rowHeight = 36.0
    /// The most rows shown before the list scrolls.
    static let visibleRows = 8
    /// How far below the top of its display the panel's top edge sits, as a share of the display's height (R1).
    public static let topShare = 0.2

    public var onQuery: ((String) -> Void)?
    public var onMove: ((Int) -> Void)?
    public var onSelect: ((Int) -> Void)?
    public var onActivate: ((ClickButton) -> Void)?
    public var onAllowAccessibility: (() -> Void)?
    public var onDismissRequest: ((QuickSearchController.CloseReason) -> Void)?

    let field = NSTextField()
    let list = QuickSearchList()
    private let appIcon: (String) -> NSImage?
    private let background = NSVisualEffectView()
    private let scroll = NSScrollView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let allow = NSButton()
    private var content = QuickSearchContent()

    public init(appIcon: @escaping (String) -> NSImage?) {
        self.appIcon = appIcon
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.fieldHeight),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        delegate = self
        title = String(localized: "Quick Search", bundle: .module)
        setAccessibilityLabel(title)
        build()
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public var isKey: Bool { isKeyWindow }

    private func build() {
        background.material = .menu
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        contentView = background

        field.placeholderString = String(localized: "Search menu bar items", bundle: .module)
        field.font = .systemFont(ofSize: 20)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.setAccessibilityIdentifier("quick-search.field")
        background.addSubview(field)

        list.onSelect = { [weak self] index in self?.onSelect?(index) }
        list.onActivate = { [weak self] in self?.onActivate?(.left) }
        scroll.documentView = list.table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        background.addSubview(scroll)

        message.font = .systemFont(ofSize: NSFont.systemFontSize)
        message.textColor = .secondaryLabelColor
        message.setAccessibilityIdentifier("quick-search.message")
        background.addSubview(message)

        allow.title = String(localized: "Allow…", bundle: .module)
        allow.bezelStyle = .push
        allow.controlSize = .regular
        allow.target = self
        allow.action = #selector(allowAccessibility(_:))
        allow.setAccessibilityIdentifier("quick-search.allow")
        background.addSubview(allow)
    }

    // MARK: - QuickSearchPresenting

    public func present(_ content: QuickSearchContent, on display: DisplayMetrics) {
        fill(content, on: display)
        if !isVisible {
            makeKeyAndOrderFront(nil)
        }
        // Only while the field is not being edited: a text field that becomes first responder selects its text, and
        // the next key typed would replace the query (R2).
        if field.currentEditor() == nil {
            makeFirstResponder(field)
        }
    }

    /// Shows `content` and places the panel on `display` without ordering it in, as `make snapshots` draws it.
    func fill(_ content: QuickSearchContent, on display: DisplayMetrics) {
        self.content = content
        field.placeholderString =
            content.navigation
            ? String(localized: "Type to jump to a menu bar item", bundle: .module)
            : String(localized: "Search menu bar items", bundle: .module)
        if field.stringValue != content.query {
            field.stringValue = content.query
        }
        list.show(content, appIcon: appIcon)
        setFrame(layout(on: display), display: true)
    }

    /// The query lives only while the panel is open (INV4): editing ends and the field forgets it as the panel goes.
    public func dismiss() {
        makeFirstResponder(nil)
        field.stringValue = ""
        content = QuickSearchContent()
        orderOut(nil)
    }

    /// Lays the field, the notice and the rows out, and returns the panel's frame on `display`: centred, its top
    /// `topShare` of the display's height below the display's top.
    @discardableResult
    func layout(on display: DisplayMetrics) -> NSRect {
        let padding = 12.0
        let rows = min(content.rows.count, Self.visibleRows)
        let text = messageText
        message.stringValue = text ?? ""
        message.isHidden = text == nil
        message.preferredMaxLayoutWidth = Self.width - 2 * padding
        let messageHeight = text == nil ? 0 : Double(message.fittingSize.height)
        allow.isHidden = content.notice != .noAccessibility
        allow.sizeToFit()
        let allowHeight = allow.isHidden ? 0 : Double(allow.frame.height) + 6
        let listHeight = Double(rows) * Self.rowHeight
        let height =
            Self.fieldHeight + (text == nil ? 0 : messageHeight + padding) + allowHeight
            + (rows > 0 ? listHeight + padding / 2 : 0)
        let size = NSSize(width: Self.width, height: height)
        background.frame = NSRect(origin: .zero, size: size)
        var y = height - Self.fieldHeight
        field.frame = NSRect(x: padding, y: y + 8, width: Self.width - 2 * padding, height: Self.fieldHeight - 16)
        if text != nil {
            y -= messageHeight + padding / 2
            message.frame = NSRect(x: padding, y: y, width: Self.width - 2 * padding, height: messageHeight)
        }
        if !allow.isHidden {
            y -= allowHeight
            allow.setFrameOrigin(NSPoint(x: padding, y: y + 3))
        }
        scroll.isHidden = rows == 0
        scroll.frame = NSRect(x: 0, y: padding / 4, width: Self.width, height: listHeight)
        let top = display.frame.maxY - display.frame.height * Self.topShare
        return NSRect(
            x: display.frame.midX - Self.width / 2, y: top - height, width: Self.width, height: height)
    }

    /// The line above the rows: the notice, or why there are none (R2.d, R4.d).
    var messageText: String? {
        switch content.notice {
        case .noAccessibility:
            return String(
                localized: "NookBar needs Accessibility to find and click menu bar items.", bundle: .module)
        case .click(let reason):
            return reason.text
        case nil:
            if content.isEmptyForQuery {
                return String(localized: "No matching items", bundle: .module)
            }
            if content.rows.isEmpty {
                return String(localized: "No menu bar items to show yet", bundle: .module)
            }
            return nil
        }
    }

    @objc private func allowAccessibility(_ sender: Any?) {
        onAllowAccessibility?()
    }

    // MARK: - Keys (R3)

    public func controlTextDidChange(_ notification: Notification) {
        onQuery?(field.stringValue)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        handle(selector, composing: textView.hasMarkedText())
    }

    /// The field editor's command `selector`: ↑ and ↓ move, Return clicks left and ⌥Return right, Escape closes; while
    /// an input method composes, every key is its own (R3.e).
    func handle(_ selector: Selector, composing: Bool) -> Bool {
        guard !composing else { return false }
        switch selector {
        case #selector(NSResponder.moveUp(_:)):
            onMove?(-1)
        case #selector(NSResponder.moveDown(_:)):
            onMove?(1)
        case #selector(NSResponder.moveLeft(_:)) where content.navigation:
            onMove?(-1)
        case #selector(NSResponder.moveRight(_:)) where content.navigation:
            onMove?(1)
        case #selector(NSResponder.insertNewline(_:)):
            onActivate?(.left)
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            onActivate?(.right)
        case #selector(NSResponder.cancelOperation(_:)):
            onDismissRequest?(.escape)
        default:
            return false
        }
        return true
    }

    // MARK: - Closing (R1)

    public func windowDidResignKey(_ notification: Notification) {
        guard isVisible else { return }
        onDismissRequest?(.resignedKey)
    }
}

/// Quick Search's rows: one column of views with the item's picture or app icon, its name, its zone and its own
/// shortcut (R4).
final class QuickSearchList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let table = NSTableView()
    var onSelect: ((Int) -> Void)?
    var onActivate: (() -> Void)?
    private var rows: [QuickSearchContent.Row] = []
    private var appIcon: (String) -> NSImage? = { _ in nil }
    private var updating = false

    override init() {
        super.init()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
        column.width = QuickSearchPanel.width
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = QuickSearchPanel.rowHeight
        table.backgroundColor = .clear
        table.style = .plain
        table.selectionHighlightStyle = .regular
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(activate(_:))
        table.refusesFirstResponder = true
        table.setAccessibilityIdentifier("quick-search.rows")
    }

    func show(_ content: QuickSearchContent, appIcon: @escaping (String) -> NSImage?) {
        rows = content.rows
        self.appIcon = appIcon
        updating = true
        table.reloadData()
        if let selection = content.selection, rows.indices.contains(selection) {
            table.selectRowIndexes(IndexSet(integer: selection), byExtendingSelection: false)
            table.scrollRowToVisible(selection)
        } else {
            table.deselectAll(nil)
        }
        updating = false
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        QuickSearchRowView(rows[row], appIcon: appIcon)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !updating, table.selectedRow >= 0 else { return }
        onSelect?(table.selectedRow)
    }

    @objc private func activate(_ sender: Any?) {
        onActivate?()
    }
}

/// One row: the picture or icon, the name, then the zone and the shortcut on the right (R4.a).
final class QuickSearchRowView: NSTableCellView {
    convenience init(_ row: QuickSearchContent.Row, appIcon: (String) -> NSImage?) {
        self.init(frame: NSRect(x: 0, y: 0, width: QuickSearchPanel.width, height: QuickSearchPanel.rowHeight))
        let icon = NSImageView(
            image: SecondaryBarCell.image(
                for: BarContent.Cell(key: row.key, appName: row.appName, width: 24, picture: row.picture),
                appIcon: appIcon) ?? NSImage())
        icon.frame = NSRect(x: 12, y: 8, width: 20, height: 20)
        icon.imageScaling = .scaleProportionallyDown
        addSubview(icon)
        let name = NSTextField(labelWithString: row.name)
        name.font = .systemFont(ofSize: 14)
        name.lineBreakMode = .byTruncatingTail
        name.frame = NSRect(x: 42, y: 9, width: 300, height: 18)
        name.setAccessibilityIdentifier("quick-search.row.name")
        addSubview(name)
        let detail = NSTextField(
            labelWithString: [row.zone?.title, row.shortcut].compactMap { $0 }.joined(separator: "   "))
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        detail.alignment = .right
        detail.frame = NSRect(x: 352, y: 10, width: QuickSearchPanel.width - 352 - 16, height: 16)
        detail.setAccessibilityIdentifier("quick-search.row.detail")
        addSubview(detail)
        textField = name
        imageView = icon
        setAccessibilityLabel(row.name)
    }
}
