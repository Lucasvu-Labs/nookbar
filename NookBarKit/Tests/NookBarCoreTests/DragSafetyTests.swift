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

    @Test(
        "the numbers: Dock level 20, 90 % of a display, 1 s after a Space change, 0.3 s of a still mouse, 2 s of waiting"
    )
    func constants() {
        #expect(DragSafety.dockLevel == 20)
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
}
