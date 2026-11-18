import AppKit
import NookBarCore
import QuartzCore

/// Quick Search's window (SEARCH-01, SEARCH-03, R1, R3, D4): a borderless, non-activating panel at the floating level that
/// becomes the key window without making NookBar the active app, on every Space and over full-screen apps. Its text
/// field takes the query; ↑, ↓, Return, ⌥Return and Escape come as the field editor's commands, which an input method
/// that composes never sends (R3.e); it closes when it stops being the key window.
public final class QuickSearchPanel: NSPanel, QuickSearchPresenting, NSWindowDelegate, NSTextFieldDelegate {
    /// The panel's width, its search field's height and its rows' height, in points (R1, R4).
    public static let width = 560.0
    public static let cornerRadius = 14.0
    static let fieldHeight = 54.0
    static let rowHeight = 42.0
    static let footerHeight = 28.0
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
    let searchIcon = NSImageView()
    let escBadge = PillBadgeView(style: .keycap, text: "esc")
    let footerBar = NSView()
    let list = QuickSearchList()
    let glassView = NSGlassEffectView()
    private let container = NSView()
    private let divider = NSBox()
    private let fieldEditor = QuickSearchFieldEditor()
    private let appIcon: (String) -> NSImage?
    private var cachedIcons: [String: NSImage?] = [:]
    private let scroll = NSScrollView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let allow = NSButton()
    private let footerSeparator = NSBox()
    private let footerLeftHint = NSTextField(labelWithString: "")
    private let footerNavHint = NSTextField(labelWithString: "")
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
        autorecalculatesKeyViewLoop = false
        delegate = self
        title = String(localized: "Quick Search", bundle: .module)
        setAccessibilityLabel(title)
        build()
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public var isKey: Bool { isKeyWindow }

    private func build() {
        glassView.style = .regular
        glassView.cornerRadius = Self.cornerRadius
        glassView.contentView = container
        contentView = glassView

        if let glassSymbol = NSImage(
            systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        {
            let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            searchIcon.image = glassSymbol.withSymbolConfiguration(config) ?? glassSymbol
            searchIcon.image?.isTemplate = true
            searchIcon.contentTintColor = .secondaryLabelColor
        }
        container.addSubview(searchIcon)

        field.placeholderString = String(localized: "Search menu bar items", bundle: .module)
        field.font = .systemFont(ofSize: 21)
        field.isBordered = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        (field.cell as? NSTextFieldCell)?.drawsBackground = false
        field.focusRingType = .none
        field.refusesFirstResponder = true
        field.delegate = self
        field.setAccessibilityIdentifier("quick-search.field")
        container.addSubview(field)

        escBadge.setAccessibilityIdentifier("quick-search.esc")
        container.addSubview(escBadge)

        divider.boxType = .separator
        divider.isHidden = true
        container.addSubview(divider)

        list.onSelect = { [weak self] index in self?.onSelect?(index) }
        list.onActivate = { [weak self] in self?.onActivate?(.left) }
        scroll.documentView = list.table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        container.addSubview(scroll)

        message.font = .systemFont(ofSize: NSFont.systemFontSize)
        message.textColor = .secondaryLabelColor
        message.setAccessibilityIdentifier("quick-search.message")
        container.addSubview(message)

        allow.title = String(localized: "Allow…", bundle: .module)
        allow.bezelStyle = .push
        allow.controlSize = .regular
        allow.target = self
        allow.action = #selector(allowAccessibility(_:))
        allow.setAccessibilityIdentifier("quick-search.allow")
        allow.sizeToFit()
        container.addSubview(allow)

        footerSeparator.boxType = .separator
        footerBar.addSubview(footerSeparator)
        footerLeftHint.font = .systemFont(ofSize: 11, weight: .medium)
        footerLeftHint.textColor = .secondaryLabelColor
        footerLeftHint.stringValue = String(localized: "↩ Open   ⌥↩ Right-click", bundle: .module)
        footerBar.addSubview(footerLeftHint)
        footerNavHint.font = .systemFont(ofSize: 11, weight: .medium)
        footerNavHint.textColor = .secondaryLabelColor
        footerNavHint.alignment = .right
        footerBar.addSubview(footerNavHint)
        footerBar.isHidden = true
        container.addSubview(footerBar)
    }

    private func cachedAppIcon(_ bundleIdentifier: String) -> NSImage? {
        if let entry = cachedIcons[bundleIdentifier] {
            return entry
        }
        let loaded = appIcon(bundleIdentifier)
        if cachedIcons.count >= 256 {
            cachedIcons.removeAll(keepingCapacity: true)
        }
        cachedIcons[bundleIdentifier] = loaded
        return loaded
    }

    // MARK: - QuickSearchPresenting

    public func present(_ content: QuickSearchContent, on display: DisplayMetrics) {
        let wasEditing = field.currentEditor() != nil
        fill(content, on: display)
        field.refusesFirstResponder = false
        if !isVisible {
            makeKeyAndOrderFront(nil)
        }
        // Only while the field is not being edited: a text field that becomes first responder selects its text, and
        // the next key typed would replace the query (R2).
        if field.currentEditor() == nil {
            makeFirstResponder(field)
        }
        if !wasEditing, let editor = field.currentEditor() {
            editor.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }
    }

    /// Shows `content` and places the panel on `display` without ordering it in, as `make snapshots` draws it.
    func fill(_ content: QuickSearchContent, on display: DisplayMetrics) {
        self.content = content
        let placeholder =
            content.navigation
            ? String(localized: "Type to jump to a menu bar item", bundle: .module)
            : String(localized: "Search menu bar items", bundle: .module)
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
        }
        if field.stringValue != content.query {
            field.stringValue = content.query
        }
        list.show(content, appIcon: { [weak self] bundle in self?.cachedAppIcon(bundle) })
        let nextFrame = layout(on: display)
        if frame != nextFrame {
            setFrame(nextFrame, display: isVisible)
        }
        list.ensureSelectionVisible(for: content.selection)
        if isVisible {
            displayIfNeeded()
        }
    }

    /// The query lives only while the panel is open (INV4): editing ends and the field forgets it as the panel goes.
    public func dismiss() {
        makeFirstResponder(nil)
        field.refusesFirstResponder = true
        if !field.stringValue.isEmpty {
            field.stringValue = ""
        }
        content = QuickSearchContent()
        orderOut(nil)
    }

    /// Lays the field, the notice and the rows out, and returns the panel's frame on `display`: centred, its top
    /// `topShare` of the display's height below the display's top.
    @discardableResult
    func layout(on display: DisplayMetrics) -> NSRect {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let padding = 16.0
        let rows = min(content.rows.count, Self.visibleRows)
        let text = messageText
        let nextMessage = text ?? ""
        if message.stringValue != nextMessage {
            message.stringValue = nextMessage
        }
        let hideMessage = text == nil
        if message.isHidden != hideMessage {
            message.isHidden = hideMessage
        }
        let maxMessageWidth = Self.width - 2 * padding
        if message.preferredMaxLayoutWidth != maxMessageWidth {
            message.preferredMaxLayoutWidth = maxMessageWidth
        }
        let messageHeight = text == nil ? 0 : Double(message.fittingSize.height)
        let hideAllow = content.notice != .noAccessibility
        if allow.isHidden != hideAllow {
            allow.isHidden = hideAllow
        }
        let allowHeight = hideAllow ? 0 : Double(allow.frame.height) + 8
        let listHeight = Double(rows) * Self.rowHeight
        let hasRows = rows > 0
        let topListInset = hasRows ? 4.0 : 0.0
        let bottomListInset = hasRows ? 4.0 : 0.0
        let footerBlock = hasRows ? Self.footerHeight : 0.0
        let messageBlock = text == nil ? 0 : messageHeight + (hasRows ? 10 : 18)
        let height =
            Self.fieldHeight + messageBlock + allowHeight + topListInset + listHeight + bottomListInset + footerBlock
        let fullRect = NSRect(origin: .zero, size: NSSize(width: Self.width, height: height))
        if glassView.frame != fullRect {
            glassView.frame = fullRect
        }
        if container.frame != fullRect {
            container.frame = fullRect
        }
        var y = height - Self.fieldHeight
        let iconRect = NSRect(x: 18, y: y + 17, width: 20, height: 20)
        if searchIcon.frame != iconRect {
            searchIcon.frame = iconRect
        }
        let escSize = escBadge.intrinsicContentSize
        let escRect = NSRect(
            x: Self.width - 16 - escSize.width, y: y + (Self.fieldHeight - escSize.height) / 2,
            width: escSize.width, height: escSize.height)
        if escBadge.frame != escRect {
            escBadge.frame = escRect
        }
        let fieldX = 46.0
        let fieldRect = NSRect(
            x: fieldX, y: y + 12, width: escRect.minX - fieldX - 10, height: 28)
        if field.frame != fieldRect {
            field.frame = fieldRect
        }
        let hideDivider = !hasRows && text == nil && hideAllow
        if divider.isHidden != hideDivider {
            divider.isHidden = hideDivider
        }
        if !hideDivider {
            let dividerRect = NSRect(x: 0, y: y, width: Self.width, height: 1)
            if divider.frame != dividerRect {
                divider.frame = dividerRect
            }
        }
        if text != nil {
            y -= messageHeight + (hasRows ? 6 : 10)
            let messageRect = NSRect(x: padding, y: y, width: Self.width - 2 * padding, height: messageHeight)
            if message.frame != messageRect {
                message.frame = messageRect
            }
        }
        if !hideAllow {
            y -= allowHeight
            let allowOrigin = NSPoint(x: padding, y: y + 4)
            if allow.frame.origin != allowOrigin {
                allow.setFrameOrigin(allowOrigin)
            }
        }
        let hideScroll = !hasRows
        if scroll.isHidden != hideScroll {
            scroll.isHidden = hideScroll
        }
        let scrollRect = NSRect(x: 0, y: footerBlock + bottomListInset, width: Self.width, height: listHeight)
        if scroll.frame != scrollRect {
            scroll.frame = scrollRect
        }
        if footerBar.isHidden != !hasRows {
            footerBar.isHidden = !hasRows
        }
        if hasRows {
            let navText =
                content.navigation && content.query.isEmpty
                ? String(localized: "↑↓←→ Navigate", bundle: .module)
                : String(localized: "↑↓ Select", bundle: .module)
            if footerNavHint.stringValue != navText {
                footerNavHint.stringValue = navText
            }
            let footerRect = NSRect(x: 0, y: 0, width: Self.width, height: Self.footerHeight)
            if footerBar.frame != footerRect {
                footerBar.frame = footerRect
            }
            footerSeparator.frame = NSRect(x: 0, y: Self.footerHeight - 1, width: Self.width, height: 1)
            footerLeftHint.frame = NSRect(x: 16, y: 6, width: 320, height: 15)
            footerNavHint.frame = NSRect(x: Self.width - 216, y: 6, width: 200, height: 15)
        }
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
        case #selector(NSResponder.moveLeft(_:)) where content.navigation && field.stringValue.isEmpty:
            onMove?(-1)
        case #selector(NSResponder.moveRight(_:)) where content.navigation && field.stringValue.isEmpty:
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

    public func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        guard let targetField = client as? NSTextField, targetField === field else { return nil }
        return fieldEditor
    }

    public func windowDidResignKey(_ notification: Notification) {
        guard isVisible else { return }
        onDismissRequest?(.resignedKey)
    }
}

@objc private protocol TextEditingActions {
    func undo(_ sender: Any?)
    func redo(_ sender: Any?)
}

/// Transparent field editor so typed text never paints an opaque rectangle over `NSGlassEffectView` (`U2`),
/// supporting standard Command editing shortcuts even while Quick Search runs as a non-activating panel (`R2`).
final class QuickSearchFieldEditor: NSTextView {
    static func editingSelector(for event: NSEvent) -> Selector? {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return nil }
        switch (flags, key) {
        case (.command, "a"): return #selector(NSText.selectAll(_:))
        case (.command, "x"): return #selector(NSText.cut(_:))
        case (.command, "c"): return #selector(NSText.copy(_:))
        case (.command, "v"): return #selector(NSText.paste(_:))
        case (.command, "z"): return #selector(TextEditingActions.undo(_:))
        case ([.command, .shift], "z"): return #selector(TextEditingActions.redo(_:))
        default: return nil
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, let selector = Self.editingSelector(for: event) {
            if NSApp?.sendAction(selector, to: nil, from: self) == true {
                return true
            }
            switch selector {
            case #selector(NSText.selectAll(_:)): selectAll(self)
            case #selector(NSText.cut(_:)): cut(self)
            case #selector(NSText.copy(_:)): copy(self)
            case #selector(NSText.paste(_:)): paste(self)
            case #selector(TextEditingActions.undo(_:)): undoManager?.undo()
            case #selector(TextEditingActions.redo(_:)): undoManager?.redo()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    init() {
        super.init(frame: .zero)
        isFieldEditor = true
        drawsBackground = false
        backgroundColor = .clear
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        isFieldEditor = true
        drawsBackground = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }
}

/// Quick Search's rows: one column of views with the item's picture or app icon, its name, its zone and its own
/// shortcut (R4).
final class QuickSearchList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let table = NSTableView()
    var onSelect: ((Int) -> Void)?
    var onActivate: (() -> Void)?
    private var rows: [QuickSearchContent.Row] = []
    private var hasLoaded = false
    private var appIcon: (String) -> NSImage? = { _ in nil }
    private var updating = false

    override init() {
        super.init()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
        column.width = QuickSearchPanel.width
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = QuickSearchPanel.rowHeight
        table.intercellSpacing = .zero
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
        let rowsChanged = !hasLoaded || rows != content.rows
        rows = content.rows
        hasLoaded = true
        self.appIcon = appIcon
        updating = true
        if rowsChanged {
            table.reloadData()
        }
        if let selection = content.selection, rows.indices.contains(selection) {
            if table.selectedRowIndexes != IndexSet(integer: selection) {
                table.selectRowIndexes(IndexSet(integer: selection), byExtendingSelection: false)
            }
        } else if !table.selectedRowIndexes.isEmpty {
            table.deselectAll(nil)
        }
        updating = false
    }

    func ensureSelectionVisible(for selection: Int?) {
        guard rows.count > QuickSearchPanel.visibleRows else {
            if let clipView = table.enclosingScrollView?.contentView, clipView.bounds.origin != .zero {
                clipView.scroll(to: .zero)
                table.enclosingScrollView?.reflectScrolledClipView(clipView)
            }
            return
        }
        if let selection, rows.indices.contains(selection) {
            table.scrollRowToVisible(selection)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        QuickSearchRowView(rows[row], appIcon: appIcon)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        QuickSearchTableRowView()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !updating, table.selectedRow >= 0 else { return }
        onSelect?(table.selectedRow)
    }

    @objc private func activate(_ sender: Any?) {
        onActivate?()
    }
}

/// Spotlight-style inset rounded row selection highlight (`R4.a`).
final class QuickSearchTableRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 2), xRadius: 9, yRadius: 9)
        NSColor.controlAccentColor.withAlphaComponent(dark ? 0.80 : 0.88).setFill()
        pill.fill()
        NSColor.white.withAlphaComponent(dark ? 0.16 : 0.24).setStroke()
        pill.lineWidth = 0.5
        pill.stroke()
    }
}

/// One row: rounded icon tile, title + optional app subtitle, and right-aligned zone/shortcut pills (`R4.a`).
final class QuickSearchRowView: NSTableCellView {
    let subtitleField = NSTextField(labelWithString: "")
    let zoneBadge = PillBadgeView(style: .zonePill)
    let shortcutBadge = PillBadgeView(style: .keycap)
    private let iconTile = NSView()
    private let nameField = NSTextField(labelWithString: "")
    private var rowPicture: ItemPicture?

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateContrast() }
    }

    convenience init(_ row: QuickSearchContent.Row, appIcon: (String) -> NSImage?) {
        self.init(frame: NSRect(x: 0, y: 0, width: QuickSearchPanel.width, height: QuickSearchPanel.rowHeight))
        rowPicture = row.picture

        iconTile.frame = NSRect(x: 18, y: 7, width: 28, height: 28)
        iconTile.wantsLayer = true
        iconTile.layer?.cornerCurve = .continuous
        iconTile.layer?.cornerRadius = 7
        addSubview(iconTile)

        let icon = NSImageView(
            image: SecondaryBarCell.image(
                for: BarContent.Cell(key: row.key, appName: row.appName, width: 24, picture: row.picture),
                appIcon: appIcon, fitting: NSSize(width: 20, height: 20)) ?? NSImage())
        icon.frame = NSRect(x: 4, y: 4, width: 20, height: 20)
        icon.imageScaling = .scaleProportionallyDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 4
        iconTile.addSubview(icon)

        var badgeRight = QuickSearchPanel.width - 16.0
        if let shortcut = row.shortcut, !shortcut.isEmpty {
            shortcutBadge.stringValue = shortcut
            let size = shortcutBadge.intrinsicContentSize
            shortcutBadge.frame = NSRect(
                x: badgeRight - size.width, y: (QuickSearchPanel.rowHeight - size.height) / 2,
                width: size.width, height: size.height)
            shortcutBadge.setAccessibilityIdentifier("quick-search.row.shortcut")
            addSubview(shortcutBadge)
            badgeRight = shortcutBadge.frame.minX - 6
        } else {
            shortcutBadge.isHidden = true
        }

        if let zone = row.zone {
            zoneBadge.stringValue = zone.title
            let size = zoneBadge.intrinsicContentSize
            zoneBadge.frame = NSRect(
                x: badgeRight - size.width, y: (QuickSearchPanel.rowHeight - size.height) / 2,
                width: size.width, height: size.height)
            zoneBadge.setAccessibilityIdentifier("quick-search.row.detail")
            addSubview(zoneBadge)
            badgeRight = zoneBadge.frame.minX - 6
        } else {
            zoneBadge.isHidden = true
        }

        let textX = 56.0
        let textWidth = max(badgeRight - textX - 8, 80)
        nameField.stringValue = row.name
        nameField.font = .systemFont(ofSize: 13.5, weight: .medium)
        nameField.lineBreakMode = .byTruncatingTail
        nameField.setAccessibilityIdentifier("quick-search.row.name")
        addSubview(nameField)

        let hasSubtitle = !row.appName.isEmpty && row.appName != row.name
        if hasSubtitle {
            nameField.frame = NSRect(x: textX, y: 20, width: textWidth, height: 17)
            subtitleField.stringValue = row.appName
            subtitleField.font = .systemFont(ofSize: 11.5, weight: .regular)
            subtitleField.textColor = .secondaryLabelColor
            subtitleField.lineBreakMode = .byTruncatingTail
            subtitleField.frame = NSRect(x: textX, y: 5, width: textWidth, height: 15)
            subtitleField.setAccessibilityIdentifier("quick-search.row.subtitle")
            addSubview(subtitleField)
        } else {
            nameField.frame = NSRect(x: textX, y: 12, width: textWidth, height: 18)
            subtitleField.isHidden = true
        }

        textField = nameField
        imageView = icon
        setAccessibilityLabel(row.name)
        updateContrast()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateContrast()
    }

    private func updateContrast() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let selected = backgroundStyle == .emphasized
        imageView?.layer?.backgroundColor =
            selected
            ? nil
            : SecondaryBarCell.contrastingBackingColor(for: rowPicture, darkAppearance: dark)?.cgColor
        iconTile.layer?.backgroundColor =
            selected
            ? NSColor.white.withAlphaComponent(0.18).cgColor
            : NSColor.labelColor.withAlphaComponent(dark ? 0.08 : 0.05).cgColor
        nameField.textColor = selected ? .white : .labelColor
        subtitleField.textColor = selected ? NSColor.white.withAlphaComponent(0.84) : .secondaryLabelColor
        zoneBadge.applyAppearance(selected: selected, dark: dark)
        shortcutBadge.applyAppearance(selected: selected, dark: dark)
    }
}

/// Vertically centered keycap or zone capsule view for Quick Search header and rows (`R4.a`).
final class PillBadgeView: NSView {
    enum Style {
        case keycap
        case zonePill
    }

    let label = NSTextField(labelWithString: "")
    private let badgeStyle: Style
    private let horizontalPadding: CGFloat
    private let verticalPadding: CGFloat
    private var selectedAppearance = false

    var stringValue: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            layoutBadge()
        }
    }

    override var intrinsicContentSize: NSSize {
        label.sizeToFit()
        let textSize = label.frame.size
        return NSSize(
            width: ceil(textSize.width) + 2 * horizontalPadding,
            height: max(ceil(textSize.height) + 2 * verticalPadding, 20))
    }

    init(style: Style, text: String = "") {
        badgeStyle = style
        horizontalPadding = style == .keycap ? 6 : 8
        verticalPadding = 3
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = style == .keycap ? 5 : 6
        label.stringValue = text
        label.font =
            style == .keycap
            ? .monospacedSystemFont(ofSize: 11, weight: .medium)
            : .systemFont(ofSize: 11, weight: .medium)
        label.alignment = .center
        label.lineBreakMode = .byClipping
        addSubview(label)
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        applyAppearance(selected: false, dark: dark)
        layoutBadge()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        centerLabel()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        applyAppearance(selected: selectedAppearance, dark: dark)
    }

    func applyAppearance(selected: Bool, dark: Bool) {
        selectedAppearance = selected
        if selected {
            label.textColor = badgeStyle == .keycap ? .white : NSColor.white.withAlphaComponent(0.95)
            layer?.backgroundColor = NSColor.white.withAlphaComponent(badgeStyle == .keycap ? 0.22 : 0.18).cgColor
            layer?.borderWidth = badgeStyle == .keycap ? 0.75 : 0
            layer?.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
        } else {
            label.textColor = .secondaryLabelColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(dark ? 0.10 : 0.06).cgColor
            layer?.borderWidth = badgeStyle == .keycap ? 0.75 : 0
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(dark ? 0.45 : 0.65).cgColor
        }
    }

    private func layoutBadge() {
        frame.size = intrinsicContentSize
        centerLabel()
    }

    private func centerLabel() {
        label.sizeToFit()
        let textSize = label.frame.size
        label.frame = NSRect(
            x: (bounds.width - textSize.width) / 2,
            y: (bounds.height - textSize.height) / 2,
            width: textSize.width,
            height: textSize.height)
    }
}
