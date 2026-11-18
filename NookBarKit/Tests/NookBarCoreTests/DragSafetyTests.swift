import Foundation
import NookBarCore
import Testing

/// When NookBar refuses to start a drag (HIDE-24, R5): numbers fixed by slice 5, with the window list as macOS 27.2
/// gave it on this Mac at idle (finding 24).
@Suite("Drag safety")
struct DragSafetyTests {
    private let display = ScreenRect(x: 0, y: 0, width: 2560, height: 1440)
    /// The Dock's window at idle on this Mac: level 20, the whole 2560 × 1440 display.
    private let idleDock = OwnedWindow(
        bundleIdentifier: "com.apple.dock", layer: 20, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 1440))

    private func conditions(_ change: (inout DragConditions) -> Void = { _ in }) -> DragConditions {
        var conditions = DragConditions(windows: [idleDock], displays: [display])
        change(&conditions)
        return conditions
    }

    /// A window of WindowManager, which draws Mission Control on macOS 27.2 (probe, 2026-11-13).
    private func windowManager(layer: Int, _ bounds: ScreenRect) -> OwnedWindow {
        OwnedWindow(bundleIdentifier: "com.apple.WindowManager", layer: layer, bounds: bounds)
    }

    @Test(
        "the numbers: Dock level 20, WindowManager level 19, 90 % of a display, 1 s after a Space change, 0.3 s of a still mouse, 2 s of waiting"
    )
    func constants() {
        #expect(DragSafety.dockLevel == 20)
        #expect(DragSafety.missionControlLevel == 19)
        #expect(DragSafety.windowManagerBundle == "com.apple.WindowManager")
        #expect(DragSafety.missionControlCover == 0.9)
        #expect(DragSafety.spaceSettle == .seconds(1))
        #expect(DragSafety.mouseStill == .milliseconds(300))
        #expect(DragSafety.waitLimit == .seconds(2))
    }

    @Test(
        "with nothing in the way, as at idle on this Mac with the Dock's display-wide window at level 20, a drag starts"
    )
    func nothingInTheWay() {
        #expect(DragSafety.block(conditions()) == nil)
        #expect(!DragSafety.missionControlOpen(windows: [idleDock], displays: [display]))
    }

    @Test(
        "Zoom, a hidden menu bar, Mission Control, Spotlight and a Space change refuse, in that order", .tags(.negative)
    )
    func refusals() {
        #expect(DragSafety.block(conditions { $0.zoomOn = true }) == .zoom)
        #expect(DragSafety.block(conditions { $0.mainMenuBarOnScreen = false }) == .menuBarHidden)
        let missionControl = OwnedWindow(bundleIdentifier: "com.apple.dock", layer: 27, bounds: display)
        #expect(DragSafety.block(conditions { $0.windows.append(missionControl) }) == .missionControl)
        let spotlight = OwnedWindow(
            bundleIdentifier: "com.apple.Spotlight", layer: 25,
            bounds: ScreenRect(x: 940, y: 300, width: 680, height: 60))
        #expect(DragSafety.block(conditions { $0.windows.append(spotlight) }) == .spotlight)
        #expect(DragSafety.block(conditions { $0.sinceSpaceChange = .milliseconds(500) }) == .spaceChanging)
        #expect(
            DragSafety.block(
                conditions {
                    $0.zoomOn = true
                    $0.windows.append(missionControl)
                }) == .zoom)
        for block in [DragBlock.zoom, .menuBarHidden, .missionControl, .spotlight, .spaceChanging] {
            #expect(!block.passes)
        }
    }

    @Test("an open menu and a mouse in use are waited for, then refuse")
    func waits() {
        #expect(DragSafety.block(conditions { $0.menuOpen = true }) == .menuOpen)
        #expect(DragSafety.block(conditions { $0.mouseButtonDown = true }) == .mouseInUse)
        #expect(DragSafety.block(conditions { $0.sinceMouseMoved = .milliseconds(100) }) == .mouseInUse)
        #expect(DragBlock.menuOpen.passes)
        #expect(DragBlock.mouseInUse.passes)
    }

    @Test(
        "a Space change 1.5 s ago, a mouse still for 0.5 s or a Spotlight window without area refuse nothing",
        .tags(.negative))
    func notInTheWay() {
        #expect(DragSafety.block(conditions { $0.sinceSpaceChange = .milliseconds(1500) }) == nil)
        #expect(DragSafety.block(conditions { $0.sinceMouseMoved = .milliseconds(500) }) == nil)
        let empty = OwnedWindow(bundleIdentifier: "com.apple.Spotlight", layer: 25, bounds: .zero)
        #expect(DragSafety.block(conditions { $0.windows.append(empty) }) == nil)
        let partial = OwnedWindow(
            bundleIdentifier: "com.apple.dock", layer: 27, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 1100))
        #expect(!DragSafety.missionControlOpen(windows: [partial], displays: [display]))
        let otherApp = OwnedWindow(bundleIdentifier: "com.example.player", layer: 27, bounds: display)
        #expect(!DragSafety.missionControlOpen(windows: [otherApp], displays: [display]))
    }

    @Test("a Dock window above its level over the second display counts too")
    func secondDisplay() {
        let builtIn = ScreenRect(x: 2560, y: 363, width: 1512, height: 982)
        let window = OwnedWindow(bundleIdentifier: "com.apple.dock", layer: 21, bounds: builtIn)
        #expect(DragSafety.missionControlOpen(windows: [window], displays: [display, builtIn]))
    }

    @Test(
        "Mission Control as macOS 27.2 drew it, WindowManager's level-19 window over the whole display, refuses (R2.a of SPEC-FURL-2026-11-13-003)"
    )
    func windowManagerMissionControl() {
        // The on-screen windows of the probe's system owners with Mission Control open on the built-in display.
        let builtIn = ScreenRect(x: 0, y: 0, width: 1512, height: 982)
        let menuBar = OwnedWindow(
            bundleIdentifier: nil, layer: 24, bounds: ScreenRect(x: 0, y: 0, width: 1512, height: 33))
        let dock = OwnedWindow(bundleIdentifier: "com.apple.dock", layer: 20, bounds: builtIn)
        let backdrop = windowManager(layer: 19, builtIn)
        let strip = windowManager(layer: 14, ScreenRect(x: 0, y: 0, width: 1512, height: 128))
        let open = DragConditions(windows: [menuBar, dock, backdrop, strip], displays: [builtIn])
        #expect(DragSafety.block(open) == .missionControl)
        #expect(DragSafety.missionControlOpen(windows: open.windows, displays: [builtIn]))
    }

    @Test(
        "WindowManager's level-19 window over the 2560 × 1440 display, or over a second display only, refuses (R2.b of SPEC-FURL-2026-11-13-003)"
    )
    func windowManagerOnEveryDisplay() {
        #expect(
            DragSafety.block(conditions { $0.windows.append(windowManager(layer: 19, display)) }) == .missionControl)
        let second = ScreenRect(x: 2560, y: 363, width: 1512, height: 982)
        #expect(
            DragSafety.missionControlOpen(
                windows: [idleDock, windowManager(layer: 19, second)], displays: [display, second]))
    }

    @Test(
        "WindowManager's desktop-level window, its strip alone and a level-19 window over 80 % of a display refuse nothing (R2.c of SPEC-FURL-2026-11-13-003)",
        .tags(.negative))
    func windowManagerAtIdle() {
        let desktop = windowManager(layer: -2_147_483_624, display)
        let strip = windowManager(layer: 14, ScreenRect(x: 0, y: 0, width: 2560, height: 128))
        let partial = windowManager(layer: 19, ScreenRect(x: 0, y: 0, width: 2560, height: 1152))
        for window in [desktop, strip, partial] {
            #expect(DragSafety.block(conditions { $0.windows.append(window) }) == nil)
        }
    }

    /// A window of Siri AI, which draws the ⌘-Space field on macOS 27.2 (owner check, 2026-11-16).
    private func siri(layer: Int, _ bounds: ScreenRect) -> OwnedWindow {
        OwnedWindow(bundleIdentifier: "com.apple.campo", layer: layer, bounds: bounds)
    }

    @Test(
        "Spotlight as macOS 27.2 draws it, Siri AI's layer-23 window, refuses from its first frame to the field (R2.a of SPEC-FURL-2026-11-18-006)"
    )
    func siriSpotlight() {
        #expect(DragSafety.siriBundle == "com.apple.campo")
        #expect(DragSafety.spotlightLevel == 23)
        // As the window logger read it after ⌘-Space on the LG display: 2500 × 1410 first, then the 640 × 57 field.
        let opening = siri(layer: 23, ScreenRect(x: 60, y: 30, width: 2500, height: 1410))
        let field = siri(layer: 23, ScreenRect(x: 960, y: 432, width: 640, height: 57))
        #expect(DragSafety.block(conditions { $0.windows.append(opening) }) == .spotlight)
        #expect(DragSafety.block(conditions { $0.windows.append(field) }) == .spotlight)
        #expect(DragSafety.spotlightOpen(windows: [field]))
    }

    @Test(
        "Siri AI's other window, at layer 0, and its field with no area refuse nothing (R2.b of SPEC-FURL-2026-11-18-006)",
        .tags(.negative))
    func siriAtIdle() {
        let other = siri(layer: 0, ScreenRect(x: 0, y: 940, width: 500, height: 500))
        let empty = siri(layer: 23, .zero)
        for window in [other, empty] {
            #expect(DragSafety.block(conditions { $0.windows.append(window) }) == nil)
            #expect(!DragSafety.spotlightOpen(windows: [window]))
        }
    }

    @Test(
        "a Spotlight window of com.apple.Spotlight, as macOS 26 draws it, still refuses (R2.c of SPEC-FURL-2026-11-18-006)"
    )
    func spotlightOfMacOS26() {
        let spotlight = OwnedWindow(
            bundleIdentifier: "com.apple.Spotlight", layer: 25,
            bounds: ScreenRect(x: 940, y: 300, width: 680, height: 60))
        #expect(DragSafety.spotlightOpen(windows: [spotlight]))
        #expect(DragSafety.block(conditions { $0.windows.append(spotlight) }) == .spotlight)
    }
}
