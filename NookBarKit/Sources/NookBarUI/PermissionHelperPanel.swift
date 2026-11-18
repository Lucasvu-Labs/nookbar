import AppKit
import NookBarCore

/// NookBar's permission helper (PERM-11, R3 and D3 of SPEC-FURL-2026-11-16-001): a small utility panel beside System
/// Settings that never makes NookBar the active app, floats on every Space, cannot be moved, since it follows System
/// Settings' window, and closes with its title bar's button. It names the permission as its row does, holds the
/// running copy's icon to drag into the list, says what to do, and offers Restart NookBar for Screen Recording. Read
/// as allowed, it says instead that macOS does not tell NookBar of a row removed while it runs, and offers Restart
/// NookBar for either permission (R1 of SPEC-FURL-2026-11-18-007). Its body is AppKit, as Quick Search's is, so that
/// its words can be read back.
public final class PermissionHelperPanel: NSPanel, PermissionHelperPresenting, NSWindowDelegate {
    /// The panel's width, in points: room for the Vietnamese words beside the icon.
    public static let width = 380.0
    /// The icon's side, in points.
    static let iconSide = 64.0
    static let inset = 16.0

    public var onClose: (() -> Void)?
    public var onRestart: (() -> Void)?
    private(set) var content: PermissionHelperContent?
    let iconView: AppIconDragView
    let restartButton = NSButton()
    private let titleLabel = NSTextField(labelWithString: "")
    private let dragLabel = NSTextField(wrappingLabelWithString: "")
    private let listedLabel = NSTextField(wrappingLabelWithString: "")
    private let removedLabel = NSTextField(wrappingLabelWithString: "")
    private let restartLabel = NSTextField(wrappingLabelWithString: "")
    private let words = NSStackView()

    public init(bundleURL: URL, icon: NSImage?) {
        iconView = AppIconDragView(bundleURL: bundleURL, icon: icon)
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 120),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        isMovableByWindowBackground = false
        animationBehavior = .none
        delegate = self
        title = String(localized: "Allow NookBar", bundle: .module)
        build()
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    /// The panel's lines of text, hidden ones included, for the tests.
    var texts: [NSTextField] {
        [titleLabel, dragLabel, listedLabel, removedLabel, restartLabel]
    }

    private func build() {
        titleLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        dragLabel.stringValue = String(localized: "Drag NookBar into the list, then turn it on.", bundle: .module)
        listedLabel.stringValue = String(
            localized:
                "Already in the list but still not allowed? Turn it off and on again, or remove it with − and drag it in again.",
            bundle: .module)
        removedLabel.stringValue = String(
            localized:
                "Removed NookBar from this list while it was running? macOS doesn't tell NookBar, so it still shows Allowed. Drag NookBar in again and turn it on, or restart NookBar to read the list again.",
            bundle: .module)
        restartLabel.stringValue = String(
            localized: "macOS applies Screen Recording after NookBar restarts.", bundle: .module)
        for label in [listedLabel, removedLabel, restartLabel] {
            label.textColor = .secondaryLabelColor
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        }
        let textWidth = Self.width - 2 * Self.inset - Self.iconSide - 12
        for label in [titleLabel, dragLabel, listedLabel, removedLabel, restartLabel] {
            label.preferredMaxLayoutWidth = textWidth
            label.widthAnchor.constraint(equalToConstant: textWidth).isActive = true
        }
        restartButton.title = String(localized: "Restart NookBar", bundle: .module)
        restartButton.bezelStyle = .push
        restartButton.target = self
        restartButton.action = #selector(restart(_:))

        words.setViews([titleLabel, dragLabel, listedLabel, removedLabel, restartLabel, restartButton], in: .top)
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 6
        // The icon and the words hang from the top; the panel's height is the taller of the two plus both insets,
        // which `contentHeight` works out, since a stack's fitting size leaves the bottom inset out (owner's check of
        // 2026-11-16: Restart NookBar was cut off).
        let container = NSView()
        for view in [iconView, words] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Self.inset),
            iconView.topAnchor.constraint(equalTo: container.topAnchor, constant: Self.inset),
            iconView.widthAnchor.constraint(equalToConstant: Self.iconSide),
            iconView.heightAnchor.constraint(equalToConstant: Self.iconSide),
            words.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            words.topAnchor.constraint(equalTo: container.topAnchor, constant: Self.inset),
            words.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Self.inset),
        ])
        contentView = container
        apply(nil)
    }

    /// Shows `content`'s words and buttons: the row's title, and Restart NookBar only when it is offered. Read as
    /// allowed, the note on a removed row takes the place of the notes for a listed NookBar and for Screen Recording.
    private func apply(_ content: PermissionHelperContent?) {
        titleLabel.stringValue = content?.permission.title ?? ""
        titleLabel.isHidden = content == nil
        let readsAllowed = content?.readsAllowed == true
        listedLabel.isHidden = readsAllowed
        removedLabel.isHidden = !readsAllowed
        let restart = content?.offersRestart == true
        restartLabel.isHidden = !restart || readsAllowed
        restartButton.isHidden = !restart
        words.layoutSubtreeIfNeeded()
        setContentSize(NSSize(width: Self.width, height: contentHeight))
    }

    /// The content's height: the taller of the icon and the words, with the inset above and below.
    private var contentHeight: Double {
        max(Double(words.fittingSize.height), Self.iconSide) + 2 * Self.inset
    }

    public var size: (width: Double, height: Double) {
        let frame = frameRect(forContentRect: NSRect(x: 0, y: 0, width: Self.width, height: contentHeight))
        return (Double(frame.width), Double(frame.height))
    }

    public func setContent(_ content: PermissionHelperContent) {
        self.content = content
        apply(content)
    }

    public func show(at frame: ScreenRect) {
        setFrame(NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height), display: true)
        if !isVisible {
            orderFrontRegardless()
        }
    }

    public func hide() {
        orderOut(nil)
    }

    /// The close button tells the model, whose controller hides the panel (R4).
    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        onClose?()
        return false
    }

    @objc private func restart(_ sender: Any?) {
        onRestart?()
    }
}

/// NookBar's icon in the helper, as something to drag (R3.b, INV4): a drag carries the running copy's bundle as a file
/// URL, as an app dragged from the Finder does, which System Settings' privacy lists take; it starts at the first
/// click, while the panel is not key, and never moves the panel.
final class AppIconDragView: NSView, NSDraggingSource {
    let bundleURL: URL
    var icon: NSImage? {
        didSet { needsDisplay = true }
    }

    init(bundleURL: URL, icon: NSImage?) {
        self.bundleURL = bundleURL
        self.icon = icon
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "NookBar's icon: drag it into the list", bundle: .module))
        toolTip = accessibilityLabel()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        icon?.draw(in: bounds)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        beginDraggingSession(with: [draggingItem()], event: event, source: self)
    }

    /// The item a drag carries: the bundle's file URL, drawn as the icon.
    func draggingItem() -> NSDraggingItem {
        let item = NSDraggingItem(pasteboardWriter: bundleURL as NSURL)
        item.setDraggingFrame(bounds, contents: icon)
        return item
    }

    /// Copy, link or generic outside NookBar, as the Finder offers for an app; nothing inside it.
    static func operations(for context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        Self.operations(for: context)
    }
}
