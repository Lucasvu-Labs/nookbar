import AppKit
import NookBarCore
import Observation

/// A mouse event on the menu bar, in AppKit's screen coordinates (R10).
public enum PointerEvent: Equatable, Sendable {
    case moved(x: Double, y: Double)
    /// `command`: ⌘ was held, as macOS needs to move a menu bar item.
    case leftDown(x: Double, y: Double, command: Bool = false)
    case leftDragged(x: Double, y: Double, command: Bool = false)
    case leftUp(x: Double, y: Double)
    case scrolled(x: Double, y: Double, deltaX: Double = 0, deltaY: Double)
}

/// Where pointer events come from: global and local mouse monitors in the app, a list in tests.
@MainActor
public protocol PointerMonitoring: AnyObject {
    var isRunning: Bool { get }
    func start(_ handler: @escaping (PointerEvent) -> Void)
    func start(_ handler: @escaping (PointerEvent) -> Void, watchDrags: Bool)
    func stop()
}

extension PointerMonitoring {
    public func start(_ handler: @escaping (PointerEvent) -> Void, watchDrags: Bool) {
        start(handler)
    }
}

/// A global and a local `NSEvent` monitor for mouse moves, left mouse downs and scrolls: mouse events only, no key, so
/// no Input Monitoring (PERM-06); events NookBar posted, which carry `SyntheticEvent.tag`, are dropped (HIDE-29). Moves
/// below the top 40 pt of a display are dropped at once, as most moves are, but one is passed on after a move in the bar
/// so that leaving it is seen.
public final class MenuBarPointerMonitor: PointerMonitoring {
    private let isTagged: (NSEvent) -> Bool
    private let pointer: () -> NSPoint
    private let displays: () -> [DisplayMetrics]
    private var monitors: [Any] = []
    private var handler: ((PointerEvent) -> Void)?
    private var wasNearBar = false
    private var trackingDragInBar = false
    private var watchDrags = false

    /// `pointer` and `displays` give the pointer's place and connected displays in AppKit coordinates.
    public init(
        isTagged: @escaping (NSEvent) -> Bool, pointer: @escaping () -> NSPoint = { NSEvent.mouseLocation },
        displays: @escaping () -> [DisplayMetrics] = { NSScreen.screens.map { DisplayMetrics($0) } }
    ) {
        self.isTagged = isTagged
        self.pointer = pointer
        self.displays = displays
    }

    public var isRunning: Bool { !monitors.isEmpty }

    public func start(_ handler: @escaping (PointerEvent) -> Void) {
        start(handler, watchDrags: false)
    }

    public func start(_ handler: @escaping (PointerEvent) -> Void, watchDrags: Bool) {
        guard monitors.isEmpty else { return }
        self.handler = handler
        self.watchDrags = watchDrags
        installMonitors()
    }

    /// Takes `handler` without installing the monitors, for tests of `take(_:)`.
    func listen(_ handler: @escaping (PointerEvent) -> Void) {
        self.handler = handler
    }

    private func installMonitors() {
        var mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .scrollWheel]
        if watchDrags {
            mask.insert([.leftMouseDragged, .leftMouseUp])
        }
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mask,
            handler: { [weak self] event in
                MainActor.assumeIsolated { self?.take(event) }
            })
        {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: mask,
            handler: { [weak self] event in
                MainActor.assumeIsolated { self?.take(event) }
                return event
            })
        {
            monitors.append(local)
        }
    }

    public func stop() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors = []
        handler = nil
        wasNearBar = false
        trackingDragInBar = false
        watchDrags = false
    }

    /// One event from either monitor: NookBar's own tagged ones are dropped (HIDE-29), moves far from the bars too.
    /// Drags that start in a menu bar stay tracked until release so a downward pointer slip still delivers `.leftUp`.
    func take(_ event: NSEvent) {
        guard !isTagged(event), let handler else { return }
        let point = pointer()
        let nearBar = MenuBarGeometry.menuBarContains(x: point.x, y: point.y, displays: displays())
        if (event.type == .leftMouseDown || event.type == .leftMouseDragged), nearBar {
            trackingDragInBar = true
        }
        let draggingInBar = trackingDragInBar && (event.type == .leftMouseDragged || event.type == .leftMouseUp)
        if event.type == .leftMouseUp {
            trackingDragInBar = false
        }
        guard nearBar || wasNearBar || draggingInBar else { return }
        wasNearBar = nearBar
        switch event.type {
        case .mouseMoved:
            handler(.moved(x: point.x, y: point.y))
        case .leftMouseDown:
            handler(.leftDown(x: point.x, y: point.y, command: event.modifierFlags.contains(.command)))
        case .leftMouseDragged:
            handler(.leftDragged(x: point.x, y: point.y, command: event.modifierFlags.contains(.command)))
        case .leftMouseUp:
            handler(.leftUp(x: point.x, y: point.y))
        case .scrollWheel:
            handler(.scrolled(x: point.x, y: point.y, deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY))
        default:
            break
        }
    }
}

/// Showing Hidden from the pointer (HIDE-03, R10, D6): the settings for hover, a click and scrolling in Settings ›
/// Menu Bar, the monitors while any is on, and the gestures in the empty stretch NookBar's collapsed pairs hold. One
/// gesture counts per entry into a stretch; nothing counts while the secondary bar or Quick Search is open.
@Observable
public final class PointerRevealController {
    @ObservationIgnored public var onShow: (() -> Void)?
    @ObservationIgnored public var onShowGesture: ((PointerReveal.Gesture) -> Void)?
    @ObservationIgnored public var onHide: (() -> Void)?
    /// Whether the secondary bar or Quick Search is open, when no gesture counts (R10.g).
    @ObservationIgnored public var isBlocked: () -> Bool = { false }

    @ObservationIgnored private let store: any SettingsStoring
    @ObservationIgnored private let frames: () -> [ControlItem: ControlFrame]
    @ObservationIgnored private let visibility: () -> ZoneVisibility
    @ObservationIgnored private let displays: () -> [DisplayMetrics]
    @ObservationIgnored private let menusEnd: () -> Double?
    @ObservationIgnored private let alwaysHiddenEmpty: () -> Bool
    @ObservationIgnored private let alwaysHiddenHoldsItems: (() -> Bool)?
    @ObservationIgnored public var onUserDragInMenuBar: (() -> Void)? {
        didSet {
            guard started else { return }
            updateMonitoring()
        }
    }
    @ObservationIgnored public var onBarEntered: (() -> Void)?
    @ObservationIgnored public var onBarExited: (() -> Void)?
    public var profileLocked: Bool = false {
        didSet {
            guard oldValue != profileLocked, started else { return }
            updateMonitoring()
        }
    }
    @ObservationIgnored private let monitor: any PointerMonitoring
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    /// The stretch the pointer is in, and whether a gesture already counted since it came in.
    @ObservationIgnored private var currentTarget: PointerReveal.Stretch?
    @ObservationIgnored private var currentDisplay: DisplayMetrics?
    @ObservationIgnored private var lastPoint: ScreenPoint?
    @ObservationIgnored private var insideMenuBar = false
    @ObservationIgnored private var dragStart: ScreenPoint?
    @ObservationIgnored private var sawDragInBar = false
    /// ⌘ was held on the press or the drag: only such a drag moves a menu bar item (review F3).
    @ObservationIgnored private var commandDrag = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var watchingDrags = false
    @ObservationIgnored private var spent = false
    /// A click that would show Hidden counts no more, after an arrow's press collapsed it (R4 of SPEC-FURL-2026-11-19-002);
    /// a click that hides Hidden still counts, and the pointer over a stretch that hides it ends this (review W1).
    @ObservationIgnored private var clickSpent = false
    @ObservationIgnored private var hover: Task<Void, Never>?
    @ObservationIgnored private var scrolls = ScrollGate()

    public init(
        settings: any SettingsStoring, frames: @escaping () -> [ControlItem: ControlFrame],
        visibility: @escaping () -> ZoneVisibility, displays: @escaping () -> [DisplayMetrics],
        menusEnd: @escaping () -> Double? = { nil }, alwaysHiddenEmpty: @escaping () -> Bool = { false },
        alwaysHiddenHoldsItems: (() -> Bool)? = nil,
        onUserDragInMenuBar: (() -> Void)? = nil,
        monitor: any PointerMonitoring,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        store = settings
        self.frames = frames
        self.visibility = visibility
        self.displays = displays
        self.menusEnd = menusEnd
        self.alwaysHiddenEmpty = alwaysHiddenEmpty
        self.alwaysHiddenHoldsItems = alwaysHiddenHoldsItems
        self.onUserDragInMenuBar = onUserDragInMenuBar
        self.monitor = monitor
        self.now = now
        self.sleep = sleep
    }

    // MARK: - Settings (R10)

    public var revealOnHover: Bool {
        get {
            access(keyPath: \.revealOnHover)
            return store.settings.menuBar.revealOnHover
        }
        set { change(\.revealOnHover, to: newValue) { $0.menuBar.revealOnHover = newValue } }
    }

    /// The hover delay in milliseconds, within `PointerReveal.delays`.
    public var hoverDelay: Int {
        get {
            access(keyPath: \.hoverDelay)
            return store.settings.menuBar.hoverDelay
        }
        set {
            let delay = PointerReveal.clamped(newValue)
            change(\.hoverDelay, to: delay) { $0.menuBar.hoverDelay = delay }
        }
    }

    public var revealOnClick: Bool {
        get {
            access(keyPath: \.revealOnClick)
            return store.settings.menuBar.revealOnClick
        }
        set { change(\.revealOnClick, to: newValue) { $0.menuBar.revealOnClick = newValue } }
    }

    public var revealOnScroll: Bool {
        get {
            access(keyPath: \.revealOnScroll)
            return store.settings.menuBar.revealOnScroll
        }
        set { change(\.revealOnScroll, to: newValue) { $0.menuBar.revealOnScroll = newValue } }
    }

    private func change<Value>(
        _ keyPath: KeyPath<PointerRevealController, Value>, to value: Value, _ apply: (inout NookBarSettings) -> Void
    ) {
        var changed = store.settings
        apply(&changed)
        guard changed != store.settings else { return }
        withMutation(keyPath: keyPath) {
            store.update(changed)
        }
        updateMonitoring()
    }

    /// Reads the settings again, as after Reset All Settings.
    public func reloadSettings() {
        withMutation(keyPath: \.revealOnHover) {}
        withMutation(keyPath: \.hoverDelay) {}
        withMutation(keyPath: \.revealOnClick) {}
        withMutation(keyPath: \.revealOnScroll) {}
        updateMonitoring()
    }

    private var wantsDrags: Bool {
        profileLocked || onUserDragInMenuBar != nil
    }

    /// Starts the monitors while a reveal gesture is enabled, a locked profile needs drag detection, or user drags are
    /// observed (R10.e: none when none of these apply).
    public func start() {
        started = true
        updateMonitoring()
    }

    public func stop() {
        started = false
        stopMonitor()
    }

    private func stopMonitor() {
        hover?.cancel()
        hover = nil
        currentTarget = nil
        currentDisplay = nil
        lastPoint = nil
        let wasInside = insideMenuBar
        insideMenuBar = false
        if wasInside {
            onBarExited?()
        }
        dragStart = nil
        sawDragInBar = false
        commandDrag = false
        watchingDrags = false
        spent = false
        clickSpent = false
        monitor.stop()
    }

    private func updateMonitoring() {
        let menuBar = store.settings.menuBar
        let wantsDrags = wantsDrags
        let wanted = menuBar.revealOnHover || menuBar.revealOnClick || menuBar.revealOnScroll || wantsDrags
        if wanted, !monitor.isRunning || watchingDrags != wantsDrags {
            if monitor.isRunning {
                monitor.stop()
            }
            watchingDrags = wantsDrags
            monitor.start({ [weak self] event in self?.handle(event) }, watchDrags: wantsDrags)
        } else if !wanted, monitor.isRunning {
            stopMonitor()
        }
    }

    // MARK: - Gestures (R10)

    public func handle(_ event: PointerEvent) {
        switch event {
        case .moved(let x, let y):
            let hitDisplay = displayContaining(x: x, y: y)
            if hitDisplay != nil, !insideMenuBar {
                insideMenuBar = true
                onBarEntered?()
            } else if hitDisplay == nil, insideMenuBar {
                insideMenuBar = false
                onBarExited?()
            }
            lastPoint = ScreenPoint(x: x, y: y)
            enter(target(atX: x, y: y), on: hitDisplay)
        case .leftDown(let x, let y, let command):
            let hitDisplay = displayContaining(x: x, y: y)
            if wantsDrags, hitDisplay != nil {
                dragStart = ScreenPoint(x: x, y: y)
                sawDragInBar = false
                commandDrag = command
            } else {
                dragStart = nil
                sawDragInBar = false
                commandDrag = false
            }
            lastPoint = ScreenPoint(x: x, y: y)
            if command {
                // A ⌘-press starts a ⌘-drag that moves an item: a hover already waiting never opens Hidden under it
                // (R4.c of SPEC-FURL-2026-11-19-001, review W3).
                hover?.cancel()
                hover = nil
            }
            if let hit = target(atX: x, y: y) {
                see(hit)
                currentDisplay = hitDisplay
                currentTarget = hit
                // Nor is the press a click that shows or hides a zone (R4); the stretch's gesture is spent until the
                // pointer leaves it.
                if command {
                    spent = true
                } else {
                    act(.click, hitting: hit)
                }
            }
        case .leftDragged(let x, let y, let command):
            guard wantsDrags, displayContaining(x: x, y: y) != nil else { break }
            if command {
                commandDrag = true
            }
            if let start = dragStart {
                if hypot(x - start.x, y - start.y) >= 4 {
                    sawDragInBar = true
                }
            } else {
                dragStart = ScreenPoint(x: x, y: y)
            }
        case .leftUp:
            // A plain drag is a click or a slide into a menu, which moves no item (review F3).
            let dragged = sawDragInBar && commandDrag
            dragStart = nil
            sawDragInBar = false
            commandDrag = false
            if wantsDrags, dragged {
                onUserDragInMenuBar?()
            }
        case .scrolled(let x, let y, let deltaX, let deltaY):
            lastPoint = ScreenPoint(x: x, y: y)
            if let hit = target(atX: x, y: y) {
                see(hit)
                currentTarget = hit
                act(.scroll(deltaX: deltaX, deltaY: deltaY), hitting: hit)
            }
        }
    }

    private func displayContaining(x: Double, y: Double) -> DisplayMetrics? {
        let all = displays()
        guard MenuBarGeometry.menuBarContains(x: x, y: y, displays: all) else { return nil }
        return all.first { x >= $0.frame.minX && x < $0.frame.maxX && y >= $0.frame.minY && y <= $0.frame.maxY }
    }

    private func target(atX x: Double, y: Double) -> PointerReveal.Stretch? {
        let all = displays()
        guard let hit = displayContaining(x: x, y: y) else { return nil }
        let stretches = PointerReveal.targets(
            frames: frames(), visibility: visibility(), display: hit, menusEnd: menusEnd(),
            alwaysHiddenEmpty: alwaysHiddenEmpty(), alwaysHiddenHoldsItems: alwaysHiddenHoldsItems?(),
            mainDisplay: all.first)
        return PointerReveal.target(atX: x, y: y, in: stretches, display: hit)
    }

    /// The pointer is in `target`'s stretch on `display`, or none: leaving or switching displays resets `spent`.
    private func enter(_ next: PointerReveal.Stretch?, on display: DisplayMetrics?) {
        guard let next, let display else {
            currentTarget = nil
            currentDisplay = nil
            spent = false
            clickSpent = false
            hover?.cancel()
            hover = nil
            return
        }
        see(next)
        let sameDisplay = currentDisplay?.frame == display.frame
        if !sameDisplay {
            spent = false
            clickSpent = false
        }
        guard !sameDisplay || next.kind != currentTarget?.kind else {
            currentTarget = next
            return
        }
        currentDisplay = display
        currentTarget = next
        hover?.cancel()
        hover = nil
        guard case .reveal = next.kind, !spent, store.settings.menuBar.revealOnHover else { return }
        let delay = Duration.milliseconds(store.settings.menuBar.hoverDelay)
        let sleep = sleep
        hover = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: delay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, !self.spent,
                let point = self.lastPoint,
                let fresh = self.target(atX: point.x, y: point.y),
                case .reveal = fresh.kind
            else { return }
            self.act(.hover, hitting: fresh)
        }
    }

    /// The pointer is over `hit`: a stretch that hides Hidden means Hidden shows again, so an arrow's collapse is over and a
    /// click that shows Hidden counts again (review W1).
    private func see(_ hit: PointerReveal.Stretch) {
        if case .collapse = hit.kind {
            clickSpent = false
        }
    }

    /// After an arrow's press collapsed Hidden, the pointer rests in the stretch that now reveals it: hover and a click
    /// that shows Hidden count no more until the pointer leaves every stretch, comes to another display or is over a
    /// stretch that hides Hidden, and a hover already waiting ends; a scroll still counts (R4 of SPEC-FURL-2026-11-19-002,
    /// review W1).
    public func spendGesture() {
        hover?.cancel()
        hover = nil
        spent = true
        clickSpent = true
    }

    private func act(_ gesture: PointerReveal.Gesture, hitting target: PointerReveal.Stretch) {
        if case .hover = gesture, spent {
            return
        }
        if case .click = gesture, clickSpent, case .reveal = target.kind {
            return
        }
        guard !isBlocked(),
            let action = PointerReveal.action(
                for: gesture, hitting: target, visibility: visibility(), settings: store.settings.menuBar)
        else { return }
        if case .scroll = gesture, !scrolls.admits(at: now()) {
            return
        }
        if case .hover = gesture {
            spent = true
        } else if case .click = gesture {
            spent = true
        }
        switch action {
        case .show:
            if let onShowGesture {
                onShowGesture(gesture)
            } else {
                onShow?()
            }
        case .hide:
            onHide?()
        }
    }
}
