import AppKit
import NookBarCore
import Observation

/// A mouse event on the menu bar, in AppKit's screen coordinates (R10).
public enum PointerEvent: Equatable, Sendable {
    case moved(x: Double, y: Double)
    case leftDown(x: Double, y: Double)
    case scrolled(x: Double, y: Double, deltaY: Double)
}

/// Where pointer events come from: global and local mouse monitors in the app, a list in tests.
@MainActor
public protocol PointerMonitoring: AnyObject {
    var isRunning: Bool { get }
    func start(_ handler: @escaping (PointerEvent) -> Void)
    func stop()
}

/// A global and a local `NSEvent` monitor for mouse moves, left mouse downs and scrolls: mouse events only, no key, so
/// no Input Monitoring (PERM-06); events NookBar posted, which carry `SyntheticEvent.tag`, are dropped (HIDE-29). Moves
/// below the top 40 pt of a display are dropped at once, as most moves are, but one is passed on after a move in the bar
/// so that leaving it is seen.
public final class MenuBarPointerMonitor: PointerMonitoring {
    private let isTagged: (NSEvent) -> Bool
    private let pointer: () -> NSPoint
    private let screens: () -> [NSRect]
    private var monitors: [Any] = []
    private var handler: ((PointerEvent) -> Void)?
    private var wasNearBar = false

    /// `pointer` and `screens` are the pointer's place and the displays' frames, in AppKit's coordinates.
    public init(
        isTagged: @escaping (NSEvent) -> Bool, pointer: @escaping () -> NSPoint = { NSEvent.mouseLocation },
        screens: @escaping () -> [NSRect] = { NSScreen.screens.map(\.frame) }
    ) {
        self.isTagged = isTagged
        self.pointer = pointer
        self.screens = screens
    }

    public var isRunning: Bool { !monitors.isEmpty }

    public func start(_ handler: @escaping (PointerEvent) -> Void) {
        guard monitors.isEmpty else { return }
        self.handler = handler
        installMonitors()
    }

    /// Takes `handler` without installing the monitors, for tests of `take(_:)`.
    func listen(_ handler: @escaping (PointerEvent) -> Void) {
        self.handler = handler
    }

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .scrollWheel]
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
    }

    /// One event from either monitor: NookBar's own tagged ones are dropped (HIDE-29), moves far from the bars too.
    func take(_ event: NSEvent) {
        guard !isTagged(event), let handler else { return }
        let point = pointer()
        let nearBar = screens().contains { frame in
            frame.contains(point) && point.y >= frame.maxY - 40
        }
        guard nearBar || wasNearBar else { return }
        wasNearBar = nearBar
        switch event.type {
        case .mouseMoved:
            handler(.moved(x: point.x, y: point.y))
        case .leftMouseDown:
            handler(.leftDown(x: point.x, y: point.y))
        case .scrollWheel:
            handler(.scrolled(x: point.x, y: point.y, deltaY: event.scrollingDeltaY))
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
    @ObservationIgnored public var onHide: (() -> Void)?
    /// Whether the secondary bar or Quick Search is open, when no gesture counts (R10.g).
    @ObservationIgnored public var isBlocked: () -> Bool = { false }

    @ObservationIgnored private let store: any SettingsStoring
    @ObservationIgnored private let frames: () -> [ControlItem: ControlFrame]
    @ObservationIgnored private let visibility: () -> ZoneVisibility
    @ObservationIgnored private let display: () -> DisplayMetrics?
    @ObservationIgnored private let monitor: any PointerMonitoring
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    /// The stretch the pointer is in, and whether a gesture already counted since it came in.
    @ObservationIgnored private var current: Zone?
    @ObservationIgnored private var spent = false
    @ObservationIgnored private var hover: Task<Void, Never>?
    @ObservationIgnored private var scrolls = ScrollGate()

    public init(
        settings: any SettingsStoring, frames: @escaping () -> [ControlItem: ControlFrame],
        visibility: @escaping () -> ZoneVisibility, display: @escaping () -> DisplayMetrics?,
        monitor: any PointerMonitoring,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        store = settings
        self.frames = frames
        self.visibility = visibility
        self.display = display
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

    /// Starts the monitors when a gesture is on (R10.e: none while all three are off).
    public func start() {
        updateMonitoring()
    }

    public func stop() {
        hover?.cancel()
        hover = nil
        monitor.stop()
    }

    private func updateMonitoring() {
        let menuBar = store.settings.menuBar
        let wanted = menuBar.revealOnHover || menuBar.revealOnClick || menuBar.revealOnScroll
        if wanted, !monitor.isRunning {
            monitor.start { [weak self] event in self?.handle(event) }
        } else if !wanted, monitor.isRunning {
            stop()
            current = nil
        }
    }

    // MARK: - Gestures (R10)

    public func handle(_ event: PointerEvent) {
        switch event {
        case .moved(let x, let y):
            enter(zone(atX: x, y: y))
        case .leftDown(let x, let y):
            enter(zone(atX: x, y: y))
            if let current {
                act(.click, in: current)
            }
        case .scrolled(let x, let y, let deltaY):
            enter(zone(atX: x, y: y))
            if let current {
                act(.scroll(deltaY: deltaY), in: current)
            }
        }
    }

    /// The stretch at (x, y) now, nil outside every stretch.
    private func zone(atX x: Double, y: Double) -> Zone? {
        guard let display = display() else { return nil }
        let stretches = PointerReveal.stretches(frames: frames(), visibility: visibility(), display: display)
        return PointerReveal.zone(atX: x, y: y, in: stretches, display: display)
    }

    /// The pointer is in `zone`'s stretch, or none: a new entry re-arms the gestures and starts the hover wait.
    private func enter(_ zone: Zone?) {
        guard zone != current else { return }
        current = zone
        spent = false
        hover?.cancel()
        hover = nil
        guard let zone, store.settings.menuBar.revealOnHover else { return }
        let delay = Duration.milliseconds(store.settings.menuBar.hoverDelay)
        let sleep = sleep
        hover = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: delay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.current == zone else { return }
            self.act(.hover, in: zone)
        }
    }

    /// One gesture per entry, none while the bar or Quick Search is open, a scroll only once per 400 ms.
    private func act(_ gesture: PointerReveal.Gesture, in zone: Zone) {
        guard !spent, !isBlocked(),
            let action = PointerReveal.action(
                for: gesture, in: zone, visibility: visibility(), settings: store.settings.menuBar)
        else { return }
        if case .scroll = gesture, !scrolls.admits(at: now()) {
            return
        }
        spent = true
        switch action {
        case .show: onShow?()
        case .hide: onHide?()
        }
    }
}
