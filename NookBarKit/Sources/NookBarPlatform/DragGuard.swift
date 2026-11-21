import AppKit
import ApplicationServices
import CoreGraphics
import NookBarCore

/// What may keep NookBar from dragging now (HIDE-24, R5): Zoom, the main display's menu bar off screen, Mission Control
/// (a WindowManager window at its level, or a Dock window above its own, over a display: ADR-FURL-2026-11-13-001), a
/// Spotlight window (Spotlight's own, or Siri AI's field on macOS 27.2), a Space change under 1 s ago, an open menu and
/// a mouse in use. It reads the window list's owners, levels and bounds, which macOS gives without Screen Recording,
/// and never a window's name; `DragSafety` in NookBarCore decides.
@MainActor
public final class DragGuard: DragConditionsReading {
    /// What the guard reads of macOS; tests replace each call.
    public struct System {
        public var zoomOn: () -> Bool
        public var windows: () -> [OwnedWindow]
        /// Each display's bounds in the coordinates of events.
        public var displays: () -> [ScreenRect]
        public var buttonDown: () -> Bool
        public var sinceMouseMoved: () -> Duration
        public var now: () -> ContinuousClock.Instant

        public init(
            zoomOn: @escaping () -> Bool, windows: @escaping () -> [OwnedWindow],
            displays: @escaping () -> [ScreenRect], buttonDown: @escaping () -> Bool,
            sinceMouseMoved: @escaping () -> Duration, now: @escaping () -> ContinuousClock.Instant
        ) {
            self.zoomOn = zoomOn
            self.windows = windows
            self.displays = displays
            self.buttonDown = buttonDown
            self.sinceMouseMoved = sinceMouseMoved
            self.now = now
        }

        public static var macOS: System {
            System(
                zoomOn: { UAZoomEnabled() },
                windows: {
                    let list =
                        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
                    return DragGuard.ownedWindows(from: list) {
                        NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
                    }
                },
                displays: {
                    var count: UInt32 = 0
                    guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
                    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
                    guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
                    return ids.prefix(Int(count)).map { id in
                        let bounds = CGDisplayBounds(id)
                        return ScreenRect(
                            x: Double(bounds.minX), y: Double(bounds.minY), width: Double(bounds.width),
                            height: Double(bounds.height))
                    }
                },
                buttonDown: { CGEventSource.buttonState(.combinedSessionState, button: .left) },
                sinceMouseMoved: {
                    let seconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved)
                    return .milliseconds(Int((seconds.isFinite ? max(seconds, 0) : 60) * 1000))
                },
                now: { ContinuousClock.now })
        }
    }

    public var onSpaceChange: (() -> Void)?

    private let menuBar: any MenuBarWindowChecking
    private let system: System
    private var spaceChangedAt: ContinuousClock.Instant?
    nonisolated(unsafe) private var observer: (any NSObjectProtocol)?
    private let center: NotificationCenter

    /// `center` is NSWorkspace's notification center, which posts `activeSpaceDidChangeNotification`.
    public init(
        menuBar: any MenuBarWindowChecking, system: System = .macOS,
        center: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        self.menuBar = menuBar
        self.system = system
        self.center = center
        observer = center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        }
    }

    deinit {
        if let observer {
            center.removeObserver(observer)
        }
    }

    private func spaceChanged() {
        spaceChangedAt = system.now()
        onSpaceChange?()
    }

    public func conditions() -> DragConditions {
        let now = system.now()
        return DragConditions(
            zoomOn: system.zoomOn(), mainMenuBarOnScreen: menuBar.mainMenuBarOnScreen, windows: system.windows(),
            displays: system.displays(), menuOpen: menuBar.isMenuOpen, mouseButtonDown: system.buttonDown(),
            sinceMouseMoved: system.sinceMouseMoved(), sinceSpaceChange: spaceChangedAt.map { $0.duration(to: now) })
    }

    /// Whether Mission Control covers a display now (ADR-FURL-2026-11-13-001), from the window list and the displays
    /// alone: a run of arranging trusts no reading of the bar taken meanwhile (SPEC-FURL-2026-11-18-006).
    public var missionControlOpen: Bool {
        DragSafety.missionControlOpen(windows: system.windows(), displays: system.displays())
    }

    /// Whether the main display's menu bar window is on screen now: a run of arranging trusts no reading of the bar taken
    /// while it is hidden (SPEC-FURL-2026-11-21-006).
    public var mainMenuBarOnScreen: Bool {
        menuBar.mainMenuBarOnScreen
    }

    /// Whether the left mouse button is held now, as during the user's ⌘-drag in the menu bar: the zones judge NookBar's
    /// items once it is released (R3 of SPEC-FURL-2026-11-19-001).
    public var mouseButtonDown: Bool {
        system.buttonDown()
    }

    /// The window list as owners' bundles, levels and bounds: `bundleOf` maps an owner's process ID to its bundle, which
    /// only identifies the Dock, WindowManager, Spotlight and Siri AI here, never an item.
    nonisolated public static func ownedWindows(from list: [[String: Any]], bundleOf: (Int32) -> String?)
        -> [OwnedWindow]
    {
        var bundles: [Int32: String?] = [:]
        return list.compactMap { window -> OwnedWindow? in
            guard let layer = window[kCGWindowLayer as String] as? Int,
                let bounds = window[kCGWindowBounds as String] as? [String: Double]
            else { return nil }
            var bundle: String?
            if let pid = window[kCGWindowOwnerPID as String] as? Int32 {
                if let known = bundles[pid] {
                    bundle = known
                } else {
                    bundle = bundleOf(pid)
                    bundles[pid] = bundle
                }
            }
            return OwnedWindow(
                bundleIdentifier: bundle, layer: layer,
                bounds: ScreenRect(
                    x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0
                ))
        }
    }
}
