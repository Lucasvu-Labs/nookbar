import AppKit
import CoreGraphics
import Foundation
import NookBarCore
import NookBarPlatform
import Testing

/// What the drag check reads (HIDE-24, R5): the window list as owners' bundles, levels and bounds, never names, and a
/// Space change from NSWorkspace's notification.
@MainActor
@Suite("Drag guard")
struct DragGuardTests {
    final class Windows: MenuBarWindowChecking {
        var mainMenuBarOnScreen = true
        var isMenuOpen = false
    }

    private final class Clock {
        var instant = ContinuousClock.now
    }

    /// Waits up to 1 s for `condition`, as a notification delivered on the main queue may come a turn later.
    private func wait(until condition: () -> Bool) async -> Bool {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private func system(clock: Clock, zoom: Bool = false, windows: [OwnedWindow] = []) -> DragGuard.System {
        DragGuard.System(
            zoomOn: { zoom }, windows: { windows },
            displays: { [ScreenRect(x: 0, y: 0, width: 2560, height: 1440)] }, buttonDown: { true },
            sinceMouseMoved: { .milliseconds(120) }, now: { clock.instant })
    }

    @Test("it reads Zoom, the menu bar, the windows, the displays, a menu, the mouse and the time since a Space change")
    func readsConditions() {
        let clock = Clock()
        let center = NotificationCenter()
        let windows = Windows()
        windows.mainMenuBarOnScreen = false
        windows.isMenuOpen = true
        let dock = OwnedWindow(bundleIdentifier: "com.apple.dock", layer: 20, bounds: .zero)
        let guardian = DragGuard(
            menuBar: windows, system: system(clock: clock, zoom: true, windows: [dock]), center: center)
        let conditions = guardian.conditions()
        #expect(conditions.zoomOn)
        #expect(!conditions.mainMenuBarOnScreen)
        #expect(conditions.windows == [dock])
        #expect(conditions.displays == [ScreenRect(x: 0, y: 0, width: 2560, height: 1440)])
        #expect(conditions.menuOpen)
        #expect(conditions.mouseButtonDown)
        #expect(conditions.sinceMouseMoved == .milliseconds(120))
        #expect(conditions.sinceSpaceChange == nil)
    }

    @Test("a Space change is told at once and counted from then")
    func spaceChange() async {
        let clock = Clock()
        let center = NotificationCenter()
        let guardian = DragGuard(menuBar: Windows(), system: system(clock: clock), center: center)
        var told = 0
        guardian.onSpaceChange = { told += 1 }
        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        #expect(await wait { told == 1 })
        clock.instant = clock.instant.advanced(by: .milliseconds(400))
        #expect(guardian.conditions().sinceSpaceChange == .milliseconds(400))
    }

    @Test("other notifications are no Space change", .tags(.negative))
    func otherNotifications() async {
        let center = NotificationCenter()
        let guardian = DragGuard(menuBar: Windows(), system: system(clock: Clock()), center: center)
        var told = 0
        guardian.onSpaceChange = { told += 1 }
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(told == 0)
        #expect(guardian.conditions().sinceSpaceChange == nil)
    }

    @Test("the window list gives each window its owner's bundle, level and bounds, looking each owner up once")
    func ownedWindows() {
        var lookups: [Int32] = []
        let list: [[String: Any]] = [
            [
                kCGWindowOwnerPID as String: Int32(703), kCGWindowLayer as String: 20,
                kCGWindowBounds as String: ["X": 0.0, "Y": 0.0, "Width": 2560.0, "Height": 1440.0],
            ],
            [
                kCGWindowOwnerPID as String: Int32(703), kCGWindowLayer as String: 27,
                kCGWindowBounds as String: ["X": 0.0, "Y": 0.0, "Width": 2560.0, "Height": 1440.0],
            ],
            [
                kCGWindowLayer as String: 24,
                kCGWindowBounds as String: ["X": 0.0, "Y": 0.0, "Width": 2560.0, "Height": 30.0],
            ],
            [kCGWindowOwnerPID as String: Int32(9)],
        ]
        let windows = DragGuard.ownedWindows(from: list) { pid in
            lookups.append(pid)
            return pid == 703 ? "com.apple.dock" : nil
        }
        #expect(
            windows == [
                OwnedWindow(
                    bundleIdentifier: "com.apple.dock", layer: 20,
                    bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 1440)),
                OwnedWindow(
                    bundleIdentifier: "com.apple.dock", layer: 27,
                    bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 1440)),
                OwnedWindow(bundleIdentifier: nil, layer: 24, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
            ])
        #expect(lookups == [703])
    }

    @Test(
        "the window list macOS 27.2 gave with Mission Control open blocks a drag as Mission Control (R2.a of SPEC-FURL-2026-11-13-003)"
    )
    func missionControlFromTheWindowList() {
        func window(_ pid: Int32, layer: Int, width: Double, height: Double) -> [String: Any] {
            [
                kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
                kCGWindowBounds as String: ["X": 0.0, "Y": 0.0, "Width": width, "Height": height],
            ]
        }
        // As the probe of 2026-11-13 read it on the built-in display: the Window Server's menu bar, the Dock's idle
        // window, then WindowManager's window over the display and its strip on top.
        let list = [
            window(415, layer: 24, width: 1512, height: 33), window(699, layer: 20, width: 1512, height: 982),
            window(688, layer: 19, width: 1512, height: 982), window(688, layer: 14, width: 1512, height: 128),
        ]
        let bundles: [Int32: String] = [699: "com.apple.dock", 688: "com.apple.WindowManager"]
        let windows = DragGuard.ownedWindows(from: list) { bundles[$0] }
        let clock = Clock()
        let guardian = DragGuard(
            menuBar: Windows(),
            system: DragGuard.System(
                zoomOn: { false }, windows: { windows },
                displays: { [ScreenRect(x: 0, y: 0, width: 1512, height: 982)] }, buttonDown: { false },
                sinceMouseMoved: { .seconds(60) }, now: { clock.instant }),
            center: NotificationCenter())
        #expect(DragSafety.block(guardian.conditions()) == .missionControl)
    }

    @Test(
        "the window list macOS 27.2 gave with ⌘-Space pressed blocks a drag as Spotlight (R2.a of SPEC-FURL-2026-11-18-006)"
    )
    func spotlightFromTheWindowList() {
        // As the window logger read it on the LG display: the Window Server's menu bar, then Siri AI's field at layer 23.
        let list: [[String: Any]] = [
            [
                kCGWindowOwnerPID as String: Int32(415), kCGWindowLayer as String: 24,
                kCGWindowBounds as String: ["X": 0.0, "Y": 0.0, "Width": 2560.0, "Height": 30.0],
            ],
            [
                kCGWindowOwnerPID as String: Int32(742), kCGWindowLayer as String: 23,
                kCGWindowBounds as String: ["X": 960.0, "Y": 432.0, "Width": 640.0, "Height": 57.0],
            ],
        ]
        let windows = DragGuard.ownedWindows(from: list) { $0 == 742 ? "com.apple.campo" : nil }
        let guardian = DragGuard(
            menuBar: Windows(), system: system(clock: Clock(), windows: windows), center: NotificationCenter())
        #expect(DragSafety.block(guardian.conditions()) == .spotlight)
    }

    @Test("Mission Control is read from the guard's window list and displays alone (R1 of SPEC-FURL-2026-11-18-006)")
    func missionControlOpen() {
        let display = ScreenRect(x: 0, y: 0, width: 2560, height: 1440)
        let idleDock = OwnedWindow(bundleIdentifier: "com.apple.dock", layer: 20, bounds: display)
        let backdrop = OwnedWindow(bundleIdentifier: "com.apple.WindowManager", layer: 19, bounds: display)
        let open = DragGuard(
            menuBar: Windows(), system: system(clock: Clock(), windows: [idleDock, backdrop]),
            center: NotificationCenter())
        #expect(open.missionControlOpen)
        let idle = DragGuard(
            menuBar: Windows(), system: system(clock: Clock(), windows: [idleDock]), center: NotificationCenter())
        #expect(!idle.missionControlOpen)
    }
}
