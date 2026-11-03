import AppKit
import ApplicationServices
import NookBarCore
import os

/// Posts mouse events as if the user made them, tagged so Furl's own monitor ignores them (spec section 4.4).
enum SyntheticMouse {
    static func post(_ type: CGEventType, at point: CGPoint, button: CGMouseButton = .left, flags: CGEventFlags = []) {
        guard
            let event = CGEvent(
                mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        else { return }
        event.flags = flags
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.tag)
        event.post(tap: .cghidEventTap)
    }

    /// The pointer's position in Quartz coordinates.
    static var location: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private static var source: CGEventSource? { CGEventSource(stateID: .hidSystemState) }
}

/// Things on screen that would catch a simulated drag instead of the menu bar.
public enum DragSafety {
    /// Why a drag would go wrong now, or `nil` when it is safe.
    public static func blocker() -> String? {
        if UAZoomEnabled() { return "Zoom is on" }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let screens = NSScreen.screens.map(\.frame.size)
        for info in list {
            let owner = info[kCGWindowOwnerName as String] as? String ?? ""
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds)
            else { continue }
            // Mission Control and Launchpad cover a whole display with a window of the Dock.
            if owner == "Dock", layer > 0, screens.contains(where: { $0 == frame.size }) {
                return "Mission Control is open"
            }
            if owner == "Spotlight", layer > 0, frame.height > 40 { return "Spotlight is open" }
        }
        return nil
    }
}

/// Moves an item by ⌘-dragging it along an eased path, then puts the pointer back where it was.
public struct CommandDragMover: ItemMoving {
    /// Where a drag in progress pressed the mouse, so quitting can let go of it.
    private static let pressed = OSAllocatedUnfairLock<CGPoint?>(initialState: nil)

    public init() {}

    public func releaseDrag() {
        guard
            let point = Self.pressed.withLock({ point in
                defer { point = nil }; return point
            })
        else { return }
        SyntheticMouse.post(.leftMouseUp, at: point, flags: .maskCommand)
    }

    public func drag(_ item: MenuBarItem, to point: CGPoint) async throws {
        guard AXIsProcessTrusted() else { throw MoveError.noAccessibility }
        if let reason = DragSafety.blocker() {
            FurlLog.move.info("Not moving \(item.id, privacy: .public): \(reason, privacy: .public)")
            throw MoveError.blocked(reason)
        }
        let watcher = SpaceChangeWatcher()
        defer { watcher.stop() }
        let original = SyntheticMouse.location
        let start = CGPoint(x: item.frame.midX, y: item.frame.midY)
        SyntheticMouse.post(.leftMouseDown, at: start, flags: .maskCommand)
        Self.pressed.withLock { $0 = start }
        defer { Self.pressed.withLock { $0 = nil } }
        var last = start
        for point in DragTrajectory.points(from: start, to: point) {
            try? await Task.sleep(for: DragTrajectory.stepInterval)
            if watcher.changed {
                // A Space switch mid-drag would drop the item on another Space's menu bar; let go where it began.
                SyntheticMouse.post(.leftMouseUp, at: start, flags: .maskCommand)
                CGWarpMouseCursorPosition(original)
                throw MoveError.blocked("The Space changed")
            }
            SyntheticMouse.post(.leftMouseDragged, at: point, flags: .maskCommand)
            last = point
        }
        SyntheticMouse.post(.leftMouseUp, at: last, flags: .maskCommand)
        CGWarpMouseCursorPosition(original)
        try? await Task.sleep(for: .milliseconds(150))
        FurlLog.move.debug("Dragged \(item.id, privacy: .public) to \(point.x, privacy: .public)")
    }
}

/// Notices a switch of Space while a drag runs.
private final class SpaceChangeWatcher: @unchecked Sendable {
    private let flag = OSAllocatedUnfairLock(initialState: false)
    private var token: NSObjectProtocol?

    init() {
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: nil
        ) { [flag] _ in flag.withLock { $0 = true } }
    }

    var changed: Bool { flag.withLock { $0 } }

    func stop() {
        if let token { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        token = nil
    }
}

/// Clicks items for the user and waits for the menus they open to close (spec section 4.5).
public struct ItemClicker: ItemClicking {
    public init() {}

    public func click(at point: CGPoint, rightButton: Bool) async throws {
        guard AXIsProcessTrusted() else { throw MoveError.noAccessibility }
        let original = SyntheticMouse.location
        let (down, up, button): (CGEventType, CGEventType, CGMouseButton) =
            rightButton ? (.rightMouseDown, .rightMouseUp, .right) : (.leftMouseDown, .leftMouseUp, .left)
        SyntheticMouse.post(down, at: point, button: button)
        SyntheticMouse.post(up, at: point, button: button)
        CGWarpMouseCursorPosition(original)
        FurlLog.click.debug("Clicked at \(point.x, privacy: .public)")
    }

    public func waitForMenuToClose(ownerPID: Int32, timeout: Duration) async {
        let waiter = MenuCloseWaiter()
        await withCheckedContinuation { continuation in
            waiter.set(continuation)
            Task { @MainActor in waiter.observe(ownerPID) }
            Task {
                try? await Task.sleep(for: timeout)
                waiter.finish()
            }
        }
        await MainActor.run { waiter.stopObserving() }
    }
}

/// One wait for kAXMenuClosedNotification. The observer's run loop source is removed as soon as the wait ends,
/// so nothing keeps listening to the app afterwards.
private final class MenuCloseWaiter: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock<CheckedContinuation<Void, Never>?>(initialState: nil)
    private var observer: AXObserver?
    private var element: AXUIElement?

    func set(_ continuation: CheckedContinuation<Void, Never>) {
        state.withLock { $0 = continuation }
    }

    func finish() {
        state.withLock { continuation in
            continuation?.resume()
            continuation = nil
        }
    }

    @MainActor
    func observe(_ pid: Int32) {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            Unmanaged<MenuCloseWaiter>.fromOpaque(context).takeUnretainedValue().finish()
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        let app = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard AXObserverAddNotification(created, app, kAXMenuClosedNotification as CFString, context) == .success
        else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        observer = created
        element = app
    }

    @MainActor
    func stopObserving() {
        guard let observer, let element else { return }
        AXObserverRemoveNotification(observer, element, kAXMenuClosedNotification as CFString)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        self.observer = nil
        self.element = nil
    }
}

/// The pointer near the menu bar, from global and local monitors (HIDE-03). Furl's synthetic events are skipped.
@MainActor
public final class MenuBarPointerMonitor: PointerMonitoring {
    private var monitors: [Any] = []

    public init() {}

    public func start(_ handler: @escaping @MainActor (PointerEvent) -> Void) {
        stop()
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .scrollWheel]
        let forward: (NSEvent) -> Void = { event in
            guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != SyntheticEvent.tag else { return }
            let point = Self.quartzLocation()
            guard Self.isNearMenuBar(point) else { return }
            switch event.type {
            case .mouseMoved: handler(.moved(point))
            case .leftMouseDown: handler(.clicked(point))
            case .scrollWheel: handler(.scrolled(point, deltaY: event.scrollingDeltaY))
            default: break
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mask,
            handler: { event in
                MainActor.assumeIsolated { forward(event) }
            })
        {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .scrollWheel],
            handler: { event in
                forward(event)
                return event
            })
        {
            monitors.append(local)
        }
    }

    public func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private static func quartzLocation() -> CGPoint {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return Geometry.quartzPoint(fromCocoa: NSEvent.mouseLocation, mainDisplayHeight: height)
    }

    /// Within the menu bar strip of any display, with a little slack below it.
    private static func isNearMenuBar(_ point: CGPoint) -> Bool {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.contains { screen in
            let top = Geometry.quartzRect(fromCocoa: screen.frame, mainDisplayHeight: height)
            let bar = screen.frame.maxY - screen.visibleFrame.maxY
            return point.x >= top.minX && point.x < top.maxX && point.y >= top.minY
                && point.y < top.minY + max(bar, 24) + 4
        }
    }
}
