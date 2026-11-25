import AppKit
import NookBarCore

/// One of NookBar's status items, as `ZonesController` sees it: its length, whether it shows, and where AppKit put it
/// (R1, R3, R9). Tests stand in a fake menu bar; the app wraps `NSStatusItem` in `StatusBarItem`. `isVisible` is
/// read only: NookBar never turns its own items off or on, so it writes no `NSStatusItem VisibleCC` key and an item the
/// user turned off in System Settings stays off (owner, 2026-11-08).
@MainActor
public protocol StatusItemHosting: AnyObject {
    var length: Double { get set }
    var isVisible: Bool { get }
    /// The frame of the item's window, whether that window is drawn and the item's `isVisible`, as AppKit reports them.
    var controlFrame: ControlFrame { get }
    /// The width of the display the item's window is on, nil before AppKit has placed it.
    var screenWidth: Double? { get }
    /// Called when the item's window moves, as when the user ⌘-drags an item, or is covered or uncovered, as when the
    /// item no longer fits in the menu bar.
    var onChange: (() -> Void)? { get set }
    /// Draws a divider's faint line, an extension's arrow, or nothing (HIDE-10, R2 of SPEC-FURL-2026-11-19-002).
    func setLine(_ line: ControlState.Line?)
    /// Whether AppKit's 16 pt outer margin is trimmed off this item (`SPEC-FURL-2026-11-24-005`).
    var isTrimmed: Bool { get }
    func setTrimmed(_ trimmed: Bool)
    /// Called when the user presses an extension's arrow, only while the arrow is drawn (R3 of SPEC-FURL-2026-11-19-002).
    var onPress: (() -> Void)? { get set }
    func remove()
}

/// An `NSStatusItem` of NookBar's: a divider, an extension or the icon. It carries the item's accessibility identifier,
/// by which a reading finds it (HIDE-33), and its autosave name.
public final class StatusBarItem: StatusItemHosting {
    /// The autosave name of each item, followed by `suffix`; the icon keeps the one it had before slice 4, so that a
    /// place the user gave it stays. The suffix is empty for NookBar itself; test copies add one of their own, so that
    /// their items never take a place macOS remembers for NookBar's (INV5, finding 19).
    public static func autosaveName(of control: ControlItem, suffix: String) -> String {
        let name =
            switch control {
            case .alwaysHiddenDivider: "NookBarAlwaysHiddenDivider"
            case .alwaysHiddenExtension: "NookBarAlwaysHiddenExtension"
            case .hiddenDivider: "NookBarHiddenDivider"
            case .hiddenFiller: "NookBarHiddenFiller"
            case .hiddenExtension: "NookBarHiddenExtension"
            case .icon: "NookBarStatusItem"
            }
        return name + suffix
    }

    public let item: NSStatusItem
    public var onChange: (() -> Void)?
    public var onPress: (() -> Void)?
    public private(set) var isTrimmed = false
    /// The control the item stands for; nil for the icon, which `StatusItemController` makes.
    private let control: ControlItem?
    private let marginTrimmer: any ControlMarginTrimming
    private let clickTarget = StatusItemClickTarget()
    nonisolated(unsafe) private var observers: [any NSObjectProtocol] = []
    private var observedWindow: NSWindow?

    /// A new item `length` points long, as NookBar makes each of its items once the one before is placed. AppKit shows it
    /// unless the user turned it off in System Settings, which NookBar leaves as it is. An extension's button takes a press
    /// only while it draws its arrow, and never one NookBar posted (`isTagged`, HIDE-29).
    public init(
        _ control: ControlItem, length: Double, nameSuffix: String,
        marginTrimmer: any ControlMarginTrimming = UntrimmedControlMargins(),
        isTagged: @escaping (NSEvent) -> Bool
    ) {
        item = NSStatusBar.system.statusItem(withLength: length)
        item.autosaveName = Self.autosaveName(of: control, suffix: nameSuffix)
        self.control = control
        self.marginTrimmer = marginTrimmer
        clickTarget.isTagged = isTagged
        clickTarget.onClick = { [weak self] in
            let event = NSApp.currentEvent
            guard Self.pressCounts(type: event?.type, modifiers: event?.modifierFlags ?? []) else { return }
            self?.onPress?()
        }
        if let button = item.button {
            button.setAccessibilityIdentifier(control.identifier)
            button.setAccessibilityLabel(String(localized: "NookBar divider", bundle: .module))
        }
    }

    /// The icon's item, which `StatusItemController` makes.
    public init(icon item: NSStatusItem) {
        self.item = item
        control = nil
        marginTrimmer = UntrimmedControlMargins()
    }

    public var length: Double {
        get { Double(item.length) }
        set { item.length = CGFloat(newValue) }
    }

    public var isVisible: Bool {
        item.isVisible
    }

    public var controlFrame: ControlFrame {
        observeMoves()
        let window = item.button?.window
        return ControlFrame(
            frame: window.map { ScreenRect($0.frame) } ?? .zero,
            drawn: window?.occlusionState.contains(.visible) ?? false,
            visible: item.isVisible)
    }

    /// Where the item is, for the secondary bar it opens (BAR-17); nil before AppKit has placed it.
    public var anchor: BarAnchor? {
        guard let window = item.button?.window, window.frame.minX != 0, let screen = window.screen else { return nil }
        return BarAnchor(frame: ScreenRect(window.frame), display: DisplayMetrics(screen))
    }

    public var screenWidth: Double? {
        guard let window = item.button?.window, window.frame.minX != 0 else { return nil }
        return window.screen.map { Double($0.frame.width) }
    }

    public func setLine(_ line: ControlState.Line?) {
        guard let button = item.button else { return }
        button.image = line.map(DividerLine.image(_:))
        // The arrow is the only mark that takes a press; any other mark, or none, takes the action off at once
        // (R3, INV2 of SPEC-FURL-2026-11-19-002).
        if let zone = Self.armedZone(for: line, on: control) {
            let hint =
                zone == .hidden
                ? String(localized: "Hide Hidden Items", bundle: .module)
                : String(localized: "Hide Always Hidden Items", bundle: .module)
            button.target = clickTarget
            button.action = #selector(StatusItemClickTarget.clicked(_:))
            button.toolTip = hint
            button.setAccessibilityLabel(hint)
        } else {
            button.target = nil
            button.action = nil
            button.toolTip = nil
            button.setAccessibilityLabel(String(localized: "NookBar divider", bundle: .module))
        }
    }

    public func setTrimmed(_ trimmed: Bool) {
        guard control != nil, isTrimmed != trimmed, marginTrimmer.setTrimmed(trimmed, on: item) else { return }
        isTrimmed = trimmed
    }

    /// The zone a press on the button collapses while it draws `line`: an extension's zone while it draws its arrow, else
    /// nil, so that no other mark, and no divider or icon, ever takes a press (INV2 of SPEC-FURL-2026-11-19-002, review W6).
    nonisolated public static func armedZone(for line: ControlState.Line?, on control: ControlItem?) -> Zone? {
        guard line == .arrow, let control, control.isExtension else { return nil }
        return control.zone
    }

    /// Whether a press with these modifiers counts as a press on the arrow: a plain left press only, so that a ⌘-press
    /// starting a ⌘-drag, an Option-press or a Control-press never collapses a zone (R3 of SPEC-FURL-2026-11-19-002).
    nonisolated public static func pressCounts(modifiers: NSEvent.ModifierFlags) -> Bool {
        modifiers.intersection([.command, .option, .control, .shift]).isEmpty
    }

    /// Whether a press reaching an arrow counts (R3, review F25): a mouse press with no modifier held, and any press with
    /// no mouse event behind it, as VoiceOver's, whatever the last event held.
    nonisolated public static func pressCounts(type: NSEvent.EventType?, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard let type, StatusItemClickTarget.isMouse(type) else { return true }
        return pressCounts(modifiers: modifiers)
    }

    public func remove() {
        stopObserving()
        NSStatusBar.system.removeStatusItem(item)
    }

    /// Watches the item's window for moves and occlusion; AppKit may give the button its window only after placing the
    /// item.
    private func observeMoves() {
        guard let window = item.button?.window, window !== observedWindow else { return }
        stopObserving()
        observedWindow = window
        observers = [NSWindow.didMoveNotification, NSWindow.didChangeOcclusionStateNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange?() }
            }
        }
    }

    private func stopObserving() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

/// The faint line a shown zone's divider draws (HIDE-10): a template image 9 pt wide, with a 1 pt line down its middle,
/// solid for Hidden and dashed for Always hidden, drawn at half opacity in the menu bar's own colour.
public enum DividerLine {
    public static let size = NSSize(width: 9, height: 16)

    public static func image(_ line: ControlState.Line) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.withAlphaComponent(0.5).setFill()
            switch line {
            case .solid:
                NSRect(x: 4, y: 0, width: 1, height: size.height).fill()
            case .dashed:
                for y in stride(from: 0.0, to: size.height, by: 4) {
                    NSRect(x: 4, y: y, width: 1, height: 2).fill()
                }
            case .arrow:
                // A ‹ drawn by hand, thinner and dimmer than NookBar's chevron icon, so that the two tell apart
                // (R2 of SPEC-FURL-2026-11-19-002).
                NSColor.black.withAlphaComponent(0.75).setStroke()
                let path = NSBezierPath()
                path.lineWidth = 1.5
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: NSPoint(x: 6, y: 12))
                path.line(to: NSPoint(x: 2.5, y: 8))
                path.line(to: NSPoint(x: 6, y: 4))
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = String(localized: "NookBar divider", bundle: .module)
        return image
    }
}

/// The target of a NookBar status item's button: it drops a click NookBar posted itself (HIDE-29) and passes the others
/// on. NookBar's spacers, groups and widgets and the extensions' arrows share it.
final class StatusItemClickTarget: NSObject {
    var onClick: (() -> Void)?
    var isTagged: (NSEvent) -> Bool = { _ in false }

    @objc func clicked(_ sender: Any?) {
        handle(NSApp.currentEvent)
    }

    /// Passes a press on, unless the event behind it is a mouse event NookBar posted (HIDE-29); a press with no mouse event
    /// behind it, as VoiceOver's, is the user's whatever the last event was (review F25).
    func handle(_ event: NSEvent?) {
        if let event, Self.isMouse(event.type), isTagged(event) { return }
        onClick?()
    }

    /// Whether an event is a mouse button's, the only kind NookBar posts and the only kind a click's modifiers count on.
    nonisolated static func isMouse(_ type: NSEvent.EventType) -> Bool {
        switch type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp: true
        default: false
        }
    }
}
