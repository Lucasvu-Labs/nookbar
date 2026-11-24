import AppKit
import NookBarCore

/// One press shield as `PressShieldController` drives it: `PressShieldPanel` in the app, a recorder in tests.
@MainActor
public protocol PressShieldHosting: AnyObject {
    /// Gives the shield its frame, in AppKit's screen coordinates, without ordering it in or out.
    func place(_ rect: ScreenRect)
    func show()
    func hide()
    func close()
}

/// NookBar's press shields (HIDE-35, SPEC-FURL-2026-11-24-002, ADR-FURL-2026-11-24-001): one transparent panel over
/// each long, drawn divider or extension, so that a press on a collapsed zone's empty stretch reaches NookBar and macOS
/// draws no pressed capsule across it. `PressShield.rects` says where; `update()` lays them as told, each time
/// `ZonesController` says its items may have changed and on display changes, Space changes and wake.
public final class PressShieldController {
    /// Called with the shields now laid, each time they change, for the log (R3.b).
    public var onChange: (([ControlItem: ScreenRect]) -> Void)?
    /// The shields laid now, by the item each one covers.
    public private(set) var covered: [ControlItem: ScreenRect] = [:]

    private let facts: () -> PressShield.Facts
    private let displays: () -> [DisplayMetrics]
    private let makeShield: () -> any PressShieldHosting
    /// The panels made so far, one per item that ever needed one, kept for the next time.
    private var shields: [ControlItem: any PressShieldHosting] = [:]
    private var stopped = false

    public init(
        facts: @escaping () -> PressShield.Facts, displays: @escaping () -> [DisplayMetrics],
        makeShield: @escaping () -> any PressShieldHosting
    ) {
        self.facts = facts
        self.displays = displays
        self.makeShield = makeShield
    }

    /// Lays the shields as the facts say now: places and shows the ones wanted, moves one whose item's window moved
    /// without hiding it, and hides the rest (R1, R3). The same facts change nothing.
    public func update() {
        guard !stopped else { return }
        let wanted = PressShield.rects(for: facts(), displays: displays())
        guard wanted != covered else { return }
        for (control, rect) in wanted where covered[control] != rect {
            let shield = shields[control] ?? makeShield()
            shields[control] = shield
            shield.place(rect)
            if covered[control] == nil {
                shield.show()
            }
        }
        for control in covered.keys where wanted[control] == nil {
            shields[control]?.hide()
        }
        covered = wanted
        onChange?(wanted)
    }

    /// Closes every shield, as NookBar does before it removes its items (R3.c, U4); nothing is laid afterwards.
    public func stop() {
        stopped = true
        for shield in shields.values {
            shield.close()
        }
        shields = [:]
        covered = [:]
    }
}

/// A press shield (D1 of SPEC-FURL-2026-11-24-002, ADR-FURL-2026-11-24-001): a borderless, non-activating, fully
/// transparent panel that takes the mouse and nothing else. It never becomes key or main, joins every Space, stays put
/// in Mission Control and has no full-screen role, so a full-screen app's Space never shows it (R2.h). Its level, the
/// main menu's plus one, puts it in front of the Window Server's Menubar window: at the main menu level a press went to
/// the menu bar instead (measured on 2026-11-24).
public final class PressShieldPanel: NSPanel, PressShieldHosting {
    public init(level: Int) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        // Set on purpose, though false is the default: a transparent window that never sets it lets a press through its
        // transparent pixels, to the menu bar's window (measured on 2026-11-24).
        ignoresMouseEvents = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        setAccessibilityElement(false)
        contentView = PressShieldView()
        // Set last: NSPanel's floating flag, among others, resets a window's level.
        self.level = NSWindow.Level(rawValue: level)
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func place(_ rect: ScreenRect) {
        setFrame(NSRect(rect), display: false)
    }

    public func show() {
        orderFrontRegardless()
    }

    public func hide() {
        orderOut(nil)
    }
}

/// The shield's content: it takes every mouse button's press, release and drag and does nothing with them, so that no
/// view behind it and no responder after it sees them. NookBar's pointer gestures read the same events before they
/// arrive here, through `MenuBarPointerMonitor`'s local monitor (R4). A scroll is left to the responder chain, which
/// has nothing to do with it.
final class PressShieldView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PressShieldView is made in code")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) {}
    override func rightMouseDragged(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func otherMouseUp(with event: NSEvent) {}
    override func otherMouseDragged(with event: NSEvent) {}
}
