import AppKit
import NookBarCore
import QuartzCore

/// The secondary bar's window (BAR-01, BAR-04, BAR-10, BAR-12, BAR-14, BAR-17, R1, R11): a borderless, non-activating
/// panel at the floating level that never becomes key or main and joins every Space, so that NookBar never becomes the
/// active app. It closes on a click outside it through a global and a local mouse monitor, which need no permission, and
/// on Escape while NookBar is active; NookBar watches no key globally (PERM-06), and events it posted itself, which carry
/// `SyntheticEvent.tag`, are ignored (HIDE-29).
public final class SecondaryBarPanel: NSPanel, BarPresenting {
    /// How far the bar slides down, and how long it takes to slide and fade in (BAR-12).
    public static let slide = 16.0
    public static let fadeDuration = 0.24
    /// Escape's key code.
    static let escape: UInt16 = 53

    public var onClick: ((ItemKey, ClickButton) -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onDismissRequest: ((SecondaryBarController.CloseReason) -> Void)?

    private let appIcon: (String) -> NSImage?
    private let reduceMotion: () -> Bool
    private let isTagged: (NSEvent) -> Bool
    private let content = SecondaryBarContentView()
    private var monitors: [Any] = []

    /// The motion of an opening (R11.a): from `slide` above its place over `fadeDuration`, or none with Reduce Motion.
    public static func motion(reduceMotion: Bool) -> (offset: Double, duration: Double) {
        reduceMotion ? (0, 0) : (slide, fadeDuration)
    }

    public init(
        appIcon: @escaping (String) -> NSImage?, reduceMotion: @escaping () -> Bool,
        isTagged: @escaping (NSEvent) -> Bool
    ) {
        self.appIcon = appIcon
        self.reduceMotion = reduceMotion
        self.isTagged = isTagged
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        setAccessibilityLabel(String(localized: "Secondary Bar", bundle: .module))
        contentView = content
        content.onClick = { [weak self] key, button in self?.onClick?(key, button) }
        content.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    /// Lays `barContent` out and places the panel under `anchor`, without showing it; returns its frame.
    func layout(_ barContent: BarContent, anchor: BarAnchor) -> NSRect {
        let size = content.show(
            barContent, appIcon: appIcon,
            maximumWidth: anchor.display.frame.width - 2 * MenuBarGeometry.panelMargin)
        let frame = NSRect(
            MenuBarGeometry.secondaryBarFrame(
                width: size.width, height: size.height, anchorMaxX: anchor.frame.maxX, on: anchor.display))
        setFrame(frame, display: false)
        return frame
    }

    public func present(_ barContent: BarContent, anchor: BarAnchor) {
        let wasVisible = isVisible
        let frame = layout(barContent, anchor: anchor)
        guard !wasVisible else {
            display()
            return
        }
        let motion = Self.motion(reduceMotion: reduceMotion())
        if motion.duration > 0 {
            setFrame(frame.offsetBy(dx: 0, dy: motion.offset), display: false)
            alphaValue = 0
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = motion.duration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().setFrame(frame, display: true)
                animator().alphaValue = 1
            }
        } else {
            alphaValue = 1
            orderFrontRegardless()
        }
        watchClicks()
    }

    public func dismiss() {
        stopWatching()
        orderOut(nil)
    }

    /// A global monitor for clicks in other apps and a local one for clicks in NookBar's other windows and Escape.
    private func watchClicks() {
        guard monitors.isEmpty else { return }
        let mouse: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mouse,
            handler: { [weak self] event in
                MainActor.assumeIsolated { self?.outside(event) }
            })
        {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: mouse.union(.keyDown),
            handler: { [weak self] event in
                let swallow = MainActor.assumeIsolated { self?.swallows(event) ?? false }
                return swallow ? nil : event
            })
        {
            monitors.append(local)
        }
    }

    private func stopWatching() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors = []
    }

    private func outside(_ event: NSEvent) {
        guard !isTagged(event) else { return }
        onDismissRequest?(.outsideClick)
    }

    /// A click in another of NookBar's windows closes the bar; a click on one of NookBar's status items is that item's
    /// to handle, so that a second click on the item that opened the bar closes it. Only Escape, which closes the bar,
    /// is swallowed.
    private func swallows(_ event: NSEvent) -> Bool {
        guard !isTagged(event) else { return false }
        if event.type == .keyDown {
            guard event.keyCode == Self.escape else { return false }
            onDismissRequest?(.escape)
            return true
        }
        if Self.dismisses(forClickIn: event.window, from: self) {
            onDismissRequest?(.outsideClick)
        }
        return false
    }

    /// Whether a click in `window`, one of NookBar's own, closes `panel` (R5 of slice 10): not a click in the panel
    /// itself, nor one on one of NookBar's status items, which is that item's to handle, so that a second click on the
    /// item that opened the bar closes it, nor one in another display's secondary bar, which lives on its own.
    static func dismisses(forClickIn window: NSWindow?, from panel: NSWindow) -> Bool {
        guard window !== panel, !(window is SecondaryBarPanel) else { return false }
        if let window, window.level == .statusBar || String(describing: type(of: window)).contains("StatusBar") {
            return false
        }
        return true
    }
}

/// The bar's content (R1, R2, R3): its members in rows, each a button with its picture, its app's icon or a menu bar
/// symbol, then the notice, with Open Settings when it is about Accessibility, or "No hidden items".
final class SecondaryBarContentView: NSVisualEffectView {
    var onClick: ((ItemKey, ClickButton) -> Void)?
    var onOpenSettings: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .menu
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    /// Lays `content` out within `maximumWidth` and returns the bar's size.
    func show(_ content: BarContent, appIcon: (String) -> NSImage?, maximumWidth: Double) -> NSSize {
        subviews.forEach { $0.removeFromSuperview() }
        let padding = SecondaryBarLayout.padding
        let spacing = SecondaryBarLayout.spacing
        let rowHeight = SecondaryBarLayout.rowHeight
        let widths = content.cells.map(\.width)
        let rows = SecondaryBarLayout.rows(widths, maximumWidth: maximumWidth)
        let grid =
            content.cells.isEmpty
            ? (width: 0.0, height: 0.0) : SecondaryBarLayout.size(widths, maximumWidth: maximumWidth)

        // The texts under the members: "No hidden items" when there are none, then the notice and its button.
        var texts: [NSView] = []
        let textWidth = max(min(maximumWidth - 2 * padding, 320), 120)
        if content.cells.isEmpty {
            texts.append(
                Self.label(String(localized: "No hidden items", bundle: .module), "secondary-bar.empty", textWidth))
        }
        if let notice = content.notice {
            texts.append(Self.label(notice.text, "secondary-bar.notice", textWidth))
            if notice == .noAccessibility {
                let button = NSButton(
                    title: String(localized: "Open Settings", bundle: .module), target: self,
                    action: #selector(openSettings(_:)))
                button.setAccessibilityIdentifier("secondary-bar.open-settings")
                button.controlSize = .small
                button.sizeToFit()
                texts.append(button)
            }
        }
        let textsHeight = texts.reduce(0) { $0 + Double($1.frame.height) } + spacing * Double(max(texts.count - 1, 0))
        let textsWidth = texts.map { Double($0.frame.width) }.max() ?? 0
        let width = max(grid.width, texts.isEmpty ? 0 : textsWidth + 2 * padding)
        let height =
            grid.height + (texts.isEmpty ? 0 : textsHeight + (content.cells.isEmpty ? 2 * padding : padding))
        frame = NSRect(x: 0, y: 0, width: width, height: height)

        // Rows from the top; AppKit's y grows upwards.
        for (rowIndex, row) in rows.enumerated() {
            var x = padding
            let y = height - padding - rowHeight - Double(rowIndex) * (rowHeight + spacing)
            for index in row {
                let cell = SecondaryBarCell(content.cells[index], appIcon: appIcon)
                cell.frame = NSRect(x: x, y: y, width: content.cells[index].width, height: rowHeight)
                cell.onClick = { [weak self] key, button in self?.onClick?(key, button) }
                addSubview(cell)
                x += content.cells[index].width + spacing
            }
        }
        var y = height - grid.height - (content.cells.isEmpty ? padding : 0)
        for text in texts {
            y -= Double(text.frame.height)
            text.setFrameOrigin(NSPoint(x: padding, y: y))
            addSubview(text)
            y -= spacing
        }
        return NSSize(width: width, height: height)
    }

    @objc private func openSettings(_ sender: Any?) {
        onOpenSettings?()
    }

    private static func label(_ text: String, _ identifier: String, _ width: Double) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.setAccessibilityIdentifier(identifier)
        label.font = .menuFont(ofSize: 0)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = width
        let size = label.fittingSize
        label.frame = NSRect(x: 0, y: 0, width: min(Double(size.width), width), height: Double(size.height))
        return label
    }
}

/// One member of the bar: a button with the item's picture, its app's icon or a menu bar symbol (R1, R2, R3). It takes
/// the first click of a panel that is not key, and tells a right click from a left one.
final class SecondaryBarCell: NSButton {
    var key: ItemKey?
    var onClick: ((ItemKey, ClickButton) -> Void)?

    convenience init(_ cell: BarContent.Cell, appIcon: (String) -> NSImage?) {
        self.init(frame: .zero)
        key = cell.key
        title = ""
        isBordered = false
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        image = Self.image(for: cell, appIcon: appIcon)
        toolTip = cell.appName
        setAccessibilityLabel(cell.appName)
        target = self
        action = #selector(clicked(_:))
    }

    /// The item's picture at its size in points, else its app's icon, else a menu bar symbol, never another app's
    /// picture for an item NookBar cannot name (BAR-02).
    static func image(for cell: BarContent.Cell, appIcon: (String) -> NSImage?) -> NSImage? {
        if let picture = cell.picture, let image = NSImage(data: picture.png), picture.pixelWidth > 0 {
            let scale = Double(picture.pixelWidth) / max(cell.width, 1)
            image.size = NSSize(
                width: Double(picture.pixelWidth) / scale,
                height: min(Double(picture.pixelHeight) / scale, SecondaryBarLayout.rowHeight))
            return image
        }
        if let icon = appIcon(cell.key.bundleIdentifier)?.copy() as? NSImage {
            icon.size = NSSize(width: 18, height: 18)
            return icon
        }
        let symbol = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: cell.appName)
        symbol?.isTemplate = true
        return symbol
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func rightMouseDown(with event: NSEvent) {
        if let key {
            onClick?(key, .right)
        }
    }

    @objc private func clicked(_ sender: Any?) {
        if let key {
            onClick?(key, .left)
        }
    }
}

extension ClickReason {
    /// The notice the bar shows (R3), and the words AppleScript and Shortcuts get (R2 of slice 12).
    public var text: String {
        switch self {
        case .noAccessibility:
            String(localized: "NookBar needs Accessibility to click hidden items.", bundle: .module)
        case .cannotPost:
            String(localized: "macOS does not let NookBar click items right now.", bundle: .module)
        case .recording:
            String(localized: "This copy of NookBar records its clicks and posts none.", bundle: .module)
        case .zonesProblem:
            String(localized: "NookBar's items are out of order, so it cannot click hidden items.", bundle: .module)
        case .arranging:
            String(localized: "NookBar is moving items. Click again in a moment.", bundle: .module)
        case .blocked:
            String(
                localized:
                    "NookBar did not click: Zoom, Mission Control, Spotlight or a change of Space was in the way.",
                bundle: .module)
        case .noRoom:
            String(localized: "The menu bar had no room to show that item.", bundle: .module)
        case .mouseInUse:
            String(localized: "NookBar did not click: the mouse was in use.", bundle: .module)
        case .interrupted:
            String(localized: "The click was interrupted.", bundle: .module)
        }
    }
}
