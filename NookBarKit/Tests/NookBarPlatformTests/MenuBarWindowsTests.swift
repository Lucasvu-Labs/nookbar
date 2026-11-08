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
            WindowFacts(owner: "OtherBarManager", layer: 24, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
            WindowFacts(owner: "Window Server", layer: 24, bounds: ScreenRect(x: 0, y: 0, width: 300, height: 30)),
            WindowFacts(owner: "Window Server", layer: 25, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
        ]
        #expect(!MenuBarWindows.mainMenuBarShown(in: others, mainDisplay: main, menuLevel: 24))
    }
}
