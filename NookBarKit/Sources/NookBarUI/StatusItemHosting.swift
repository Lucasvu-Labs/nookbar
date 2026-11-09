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
    /// Draws a divider's faint line, or nothing (HIDE-10).
    func setLine(_ line: ControlState.Line?)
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
            case .hiddenExtension: "NookBarHiddenExtension"
            case .icon: "NookBarStatusItem"
            }
        return name + suffix
    }

    public let item: NSStatusItem
    public var onChange: (() -> Void)?
    nonisolated(unsafe) private var observers: [any NSObjectProtocol] = []
    private var observedWindow: NSWindow?

    /// A new item `length` points long, as NookBar makes each of its items once the one before is placed. AppKit shows it
    /// unless the user turned it off in System Settings, which NookBar leaves as it is.
    public init(_ control: ControlItem, length: Double, nameSuffix: String) {
        item = NSStatusBar.system.statusItem(withLength: length)
        item.autosaveName = Self.autosaveName(of: control, suffix: nameSuffix)
        if let button = item.button {
            button.setAccessibilityIdentifier(control.identifier)
            button.setAccessibilityLabel(String(localized: "NookBar divider", bundle: .module))
        }
    }

    /// The icon's item, which `StatusItemController` makes.
    public init(icon item: NSStatusItem) {
        self.item = item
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
        item.button?.image = line.map(DividerLine.image(_:))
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
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = String(localized: "NookBar divider", bundle: .module)
        return image
    }
}
