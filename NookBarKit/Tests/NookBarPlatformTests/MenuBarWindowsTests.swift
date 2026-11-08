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
