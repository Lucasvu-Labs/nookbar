import CoreGraphics
import Foundation
import NookBarCore
import NookBarPlatform
import Testing

/// Whether the main display's menu bar is on screen, from the window list (HIDE-19, finding 10).
@Suite("Menu bar windows")
struct MenuBarWindowsTests {
    private let main = ScreenRect(x: 0, y: 0, width: 2560, height: 1440)

    /// The Window Server's windows on this Mac on 2026-11-07: a Menubar on each display, and the underbelly below.
    private let thisMac = [
        WindowFacts(owner: "Window Server", layer: 24, bounds: ScreenRect(x: 2560, y: 363, width: 1512, height: 33)),
        WindowFacts(owner: "Window Server", layer: 24, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
        WindowFacts(
            owner: "Window Server", layer: -2_147_483_602, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 122)),
    ]

    @Test("this Mac's window list shows the main display's menu bar")
    func shown() {
        #expect(MenuBarWindows.mainMenuBarShown(in: thisMac, mainDisplay: main, menuLevel: 24))
    }

    @Test("under a full-screen video only the other display's menu bar is listed", .tags(.negative))
    func fullScreenVideo() {
        let video = thisMac.filter { $0.bounds.x != 0 || $0.layer != 24 }
        #expect(!MenuBarWindows.mainMenuBarShown(in: video, mainDisplay: main, menuLevel: 24))
    }

    @Test("an open menu is a window at the pop-up menu level, 101 on macOS 27.2")
    func menuOpen() {
        let menu = WindowFacts(
            owner: "Example", layer: 101, bounds: ScreenRect(x: 1900, y: 30, width: 220, height: 180))
        #expect(MenuBarWindows.menuOpen(in: thisMac + [menu], popUpLevel: 101))
    }

    @Test("this Mac's windows with no menu open, and an empty window at 101, mean no menu", .tags(.negative))
    func noMenu() {
        #expect(!MenuBarWindows.menuOpen(in: thisMac, popUpLevel: 101))
        let empty = WindowFacts(owner: "Example", layer: 101, bounds: ScreenRect(x: 0, y: 0, width: 0, height: 0))
        #expect(!MenuBarWindows.menuOpen(in: thisMac + [empty], popUpLevel: 101))
    }

    @Test("another app's window across the top, or a short window, is not the menu bar", .tags(.negative))
    func notTheMenuBar() {
        let others = [
            WindowFacts(owner: "Another App", layer: 24, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
            WindowFacts(owner: "Window Server", layer: 24, bounds: ScreenRect(x: 0, y: 0, width: 300, height: 30)),
            WindowFacts(owner: "Window Server", layer: 25, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
        ]
        #expect(!MenuBarWindows.mainMenuBarShown(in: others, mainDisplay: main, menuLevel: 24))
    }

    /// The window list as `CGWindowListCopyWindowInfo` gives it, front to back.
    private func window(_ owner: String, pid: Int32, number: Int, layer: Int, x: Double, height: Double) -> [String:
        Any]
    {
        [
            kCGWindowOwnerName as String: owner, kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: number,
            kCGWindowLayer as String: layer,
            kCGWindowBounds as String: ["X": x, "Y": 0.0, "Width": 2560.0, "Height": height],
        ]
    }

    @Test("R2, R9: the windows at the menu level, front to back: the Window Server's, this copy's by number, others")
    func menuLevelWindows() {
        let list = [
            window("Window Server", pid: 400, number: 10, layer: 24, x: 0, height: 30),
            window("NookBar", pid: 777, number: 41, layer: 24, x: 0, height: 34),
            window("NookBar", pid: 778, number: 52, layer: 24, x: 0, height: 30),
            window("Another App", pid: 900, number: 60, layer: 24, x: 0, height: 30),
            window("Window Server", pid: 400, number: 11, layer: 0, x: 0, height: 1440),
        ]
        let bar = ScreenRect(x: 0, y: 0, width: 2560, height: 30)
        #expect(
            MenuBarWindows.menuLevelWindows(in: list, ownProcess: 777, menuLevel: 24) == [
                MenuLevelWindow(owner: .windowServer, bounds: bar),
                MenuLevelWindow(owner: .this(window: 41), bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 34)),
                MenuLevelWindow(owner: .otherNookBar, bounds: bar),
                MenuLevelWindow(owner: .other, bounds: bar),
            ])
    }

    @Test("a window with no owner, layer or bounds is left out", .tags(.negative))
    func incompleteWindows() {
        var noBounds = window("Window Server", pid: 400, number: 10, layer: 24, x: 0, height: 30)
        noBounds[kCGWindowBounds as String] = nil
        var noLayer = window("Window Server", pid: 400, number: 12, layer: 24, x: 0, height: 30)
        noLayer[kCGWindowLayer as String] = nil
        #expect(MenuBarWindows.menuLevelWindows(in: [noBounds, noLayer], ownProcess: 777, menuLevel: 24).isEmpty)
    }

    @Test("STYLE-01: the menu level is read at run time, 24 on macOS 26 and 27")
    @MainActor
    func menuLevel() {
        #expect(
            MenuBarWindows(osMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion).menuLevel == 24)
        // This Mac's window list can be read with no permission and holds each display's menu bar.
        let windows = MenuBarWindows(osMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
            .menuLevelWindows()
        #expect(windows != nil)
    }

    @Test(
        "a third-party popover attached under the menu bar counts as an open menu while NookBar's own panel does not (SPEC-005 R7)"
    )
    func popoverDetection() {
        let displays = [
            DisplayMetrics(
                frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
                visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        ]
        let ownPanel = WindowFacts(
            owner: "NookBar", ownerPID: 777, layer: 25, alpha: 1,
            bounds: ScreenRect(x: 1900, y: 36, width: 280, height: 48))
        let normalWindow = WindowFacts(
            owner: "TextEdit", ownerPID: 500, layer: 0, alpha: 1,
            bounds: ScreenRect(x: 200, y: 30, width: 600, height: 500))
        #expect(
            !MenuBarWindows.menuOpen(
                in: thisMac + [ownPanel, normalWindow], ownPID: 777, displays: displays, normalLevel: 0, popUpLevel: 101
            ))

        let popover = WindowFacts(
            owner: "Control Center", ownerPID: 400, layer: 25, alpha: 1,
            bounds: ScreenRect(x: 2200, y: 30, width: 320, height: 360))
        #expect(
            MenuBarWindows.menuOpen(
                in: thisMac + [ownPanel, normalWindow, popover], ownPID: 777, displays: displays, normalLevel: 0,
                popUpLevel: 101))
    }

    /// macOS 26's status windows: Control Center's process (PID 400) hosts every status item; PID 500 is another app
    /// that names its process "Control Center".
    private static func bundle(_ pid: Int32) -> String? {
        switch pid {
        case 400: "com.apple.controlcenter"
        case 401: "com.apple.systemuiserver"
        case 500: "com.example.impostor"
        default: nil
        }
    }

    @Test(
        "R3.a: on macOS 27 only the Window Server's menu bar window counts; Control Center's windows never do",
        .tags(.negative))
    func macOS27IgnoresControlCenterWindows() {
        let ccFullBar = [
            WindowFacts(
                owner: "Control Center", ownerPID: 400, layer: 24,
                bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30))
        ]
        let ccStatusOnly = [
            WindowFacts(
                owner: "Control Center", ownerPID: 400, layer: 25,
                bounds: ScreenRect(x: 2410, y: 0, width: 96, height: 30))
        ]
        for windows in [ccFullBar, ccStatusOnly] {
            #expect(
                !MenuBarWindows.mainMenuBarShown(
                    in: windows, mainDisplay: main, menuLevel: 24, macOS26Fallbacks: false, topBarVisible: true,
                    bundleOf: Self.bundle))
        }
        let rawStatusItem: [String: Any] = [
            kCGWindowOwnerName as String: "Control Center",
            kCGWindowOwnerPID as String: Int32(400),
            kCGWindowNumber as String: 19,
            kCGWindowLayer as String: 25,
            kCGWindowBounds as String: ["X": 2410.0, "Y": 0.0, "Width": 96.0, "Height": 30.0],
        ]
        let rawWideCC = window("Control Center", pid: 400, number: 20, layer: 24, x: 0, height: 30)
        #expect(
            MenuBarWindows.menuLevelWindows(
                in: [rawStatusItem, rawWideCC], ownProcess: 777, menuLevel: 24, macOS26Fallbacks: false,
                bundleOf: Self.bundle) == [
                    MenuLevelWindow(owner: .other, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30))
                ])
    }

    @Test("R4.a: on macOS 26 Control Center's windows count by its bundle ID, whatever the process's localized name")
    func macOS26CountsControlCenterByBundle() {
        let localized = [
            WindowFacts(
                owner: "Trung tâm điều khiển", ownerPID: 400, layer: 25,
                bounds: ScreenRect(x: 2410, y: 0, width: 96, height: 30))
        ]
        #expect(
            MenuBarWindows.mainMenuBarShown(
                in: localized, mainDisplay: main, menuLevel: 24, macOS26Fallbacks: true, topBarVisible: true,
                bundleOf: Self.bundle))
        // With the top strip not visible (auto-hide, full screen), a status item alone is not the bar, and a tall
        // popover below the bar never counts.
        #expect(
            !MenuBarWindows.mainMenuBarShown(
                in: localized, mainDisplay: main, menuLevel: 24, macOS26Fallbacks: true, topBarVisible: false,
                bundleOf: Self.bundle))
        let popover = [
            WindowFacts(
                owner: "Trung tâm điều khiển", ownerPID: 400, layer: 25,
                bounds: ScreenRect(x: 2200, y: 30, width: 320, height: 360))
        ]
        #expect(
            !MenuBarWindows.mainMenuBarShown(
                in: popover, mainDisplay: main, menuLevel: 24, macOS26Fallbacks: true, topBarVisible: true,
                bundleOf: Self.bundle))
        let wideBar = [
            WindowFacts(
                owner: "Trung tâm điều khiển", ownerPID: 400, layer: 24,
                bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30))
        ]
        #expect(
            MenuBarWindows.mainMenuBarShown(
                in: wideBar, mainDisplay: main, menuLevel: 24, macOS26Fallbacks: true, bundleOf: Self.bundle))

        let rawStatusItem: [String: Any] = [
            kCGWindowOwnerName as String: "Trung tâm điều khiển",
            kCGWindowOwnerPID as String: Int32(400),
            kCGWindowNumber as String: 19,
            kCGWindowLayer as String: 25,
            kCGWindowBounds as String: ["X": 2410.0, "Y": 0.0, "Width": 96.0, "Height": 30.0],
        ]
        let rawOverlay = window("NookBar", pid: 777, number: 41, layer: 24, x: 0, height: 30)
        #expect(
            MenuBarWindows.menuLevelWindows(
                in: [rawStatusItem, rawOverlay], ownProcess: 777, menuLevel: 24, macOS26Fallbacks: true,
                bundleOf: Self.bundle) == [
                    MenuLevelWindow(owner: .statusBarItem, bounds: ScreenRect(x: 2410, y: 0, width: 96, height: 30)),
                    MenuLevelWindow(owner: .this(window: 41), bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
                ])
    }

    @Test("R4.b: on macOS 26 another app that names its process Control Center is never the bar", .tags(.negative))
    func macOS26IgnoresAnImpostorName() {
        let impostor = [
            WindowFacts(
                owner: "Control Center", ownerPID: 500, layer: 25,
                bounds: ScreenRect(x: 2410, y: 0, width: 96, height: 30)),
            WindowFacts(
                owner: "Control Center", ownerPID: 500, layer: 24,
                bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
        ]
        #expect(
            !MenuBarWindows.mainMenuBarShown(
                in: impostor, mainDisplay: main, menuLevel: 24, macOS26Fallbacks: true, topBarVisible: true,
                bundleOf: Self.bundle))
        let rawImpostor: [String: Any] = [
            kCGWindowOwnerName as String: "Control Center",
            kCGWindowOwnerPID as String: Int32(500),
            kCGWindowNumber as String: 23,
            kCGWindowLayer as String: 25,
            kCGWindowBounds as String: ["X": 2410.0, "Y": 0.0, "Width": 96.0, "Height": 30.0],
        ]
        #expect(
            MenuBarWindows.menuLevelWindows(
                in: [rawImpostor], ownProcess: 777, menuLevel: 24, macOS26Fallbacks: true, bundleOf: Self.bundle
            ).isEmpty)
    }
}
