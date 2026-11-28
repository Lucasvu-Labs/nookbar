import NookBarCore
import Testing

@Suite("Menu bar presence and the overlays' order")
struct MenuBarPresenceTests {
    private let external = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
    private let builtIn = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32)
    /// The Window Server's menu bar windows, in the window list's coordinates.
    private let externalBar = MenuLevelWindow(
        owner: .windowServer, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30))
    private let builtInBar = MenuLevelWindow(
        owner: .windowServer, bounds: ScreenRect(x: 2560, y: 363, width: 1512, height: 33))

    private func overlay(_ number: Int, on bar: MenuLevelWindow) -> MenuLevelWindow {
        MenuLevelWindow(owner: .this(window: number), bounds: bar.bounds)
    }

    @Test("R9: each display's menu bar window is found by its bounds, the main display first")
    func barsFound() {
        let presence = MenuBarPresence.read([externalBar, builtInBar], displays: [external, builtIn])
        #expect(presence == [.shown(externalBar.bounds), .shown(builtInBar.bounds)])
    }

    @Test("R9.c: a display whose menu bar window is not on screen, as under a full-screen app, has its bar hidden")
    func barHidden() {
        let presence = MenuBarPresence.read([externalBar], displays: [external, builtIn])
        #expect(presence == [.shown(externalBar.bounds), .hidden])
    }

    @Test("R9.d: a window list that cannot be read leaves every display unknown", .tags(.negative))
    func unreadable() {
        #expect(MenuBarPresence.read(nil, displays: [external, builtIn]) == [.unknown, .unknown])
    }

    @Test(
        "a window of another owner, or one of the Window Server off the display's top, is no menu bar",
        .tags(.negative))
    func otherWindows() {
        let lower = MenuLevelWindow(owner: .windowServer, bounds: ScreenRect(x: 0, y: 40, width: 2560, height: 30))
        let other = MenuLevelWindow(owner: .other, bounds: externalBar.bounds)
        let narrow = MenuLevelWindow(owner: .windowServer, bounds: ScreenRect(x: 0, y: 0, width: 1280, height: 30))
        #expect(MenuBarPresence.read([lower, other, narrow], displays: [external]) == [.hidden])
    }

    @Test("R2.a: an overlay listed after its display's menu bar window sits behind it")
    func behind() {
        let windows = [externalBar, overlay(41, on: externalBar), builtInBar, overlay(42, on: builtInBar)]
        #expect(MenuBarPresence.isBehindMenuBar(window: 41, display: externalBar.bounds, in: windows) == true)
        #expect(
            MenuBarPresence.isBehindMenuBar(
                window: 42, display: ScreenRect(x: 2560, y: 363, width: 1512, height: 982), in: windows) == true)
    }

    @Test("R2.b: an overlay listed before its display's menu bar window covers it", .tags(.negative))
    func inFront() {
        let windows = [overlay(41, on: externalBar), externalBar]
        #expect(MenuBarPresence.isBehindMenuBar(window: 41, display: externalBar.bounds, in: windows) == false)
    }

    @Test("an overlay or a menu bar missing from the list cannot be judged", .tags(.negative))
    func missing() {
        #expect(MenuBarPresence.isBehindMenuBar(window: 41, display: externalBar.bounds, in: [externalBar]) == nil)
        #expect(
            MenuBarPresence.isBehindMenuBar(
                window: 41, display: externalBar.bounds, in: [overlay(41, on: externalBar)]) == nil)
    }

    @Test("R7.a, R7.d: the windows of processes named NookBar at the menu level are counted, this one's included")
    func nookBarWindows() {
        let others = MenuLevelWindow(owner: .otherNookBar, bounds: externalBar.bounds)
        #expect(MenuBarPresence.nookBarWindows(in: [externalBar, builtInBar]) == 0)
        #expect(MenuBarPresence.nookBarWindows(in: [externalBar, overlay(41, on: externalBar), others]) == 2)
        #expect(MenuBarPresence.nookBarWindows(in: nil) == 0)
    }

    @Test(
        "SPEC-NOOKBAR-2026-11-26-002 R2.a, R2.b: macOS 26 statusBarItem in top strip marks visible bar shown and behind, but stays hidden when bar auto-hides",
        .tags(.negative))
    func macOS26TransparentMenuBarPresence() {
        let ccItem = MenuLevelWindow(
            owner: .statusBarItem, bounds: ScreenRect(x: 2420, y: 0, width: 88, height: 30))
        let myOverlay = MenuLevelWindow(
            owner: .this(window: 41), bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30))
        let presence = MenuBarPresence.read([ccItem, myOverlay], displays: [external, builtIn])
        #expect(presence == [.shown(ScreenRect(x: 0, y: 0, width: 2560, height: 30)), .hidden])
        #expect(
            MenuBarPresence.isBehindMenuBar(
                window: 41, display: ScreenRect(x: 0, y: 0, width: 2560, height: 1440), in: [ccItem, myOverlay])
                == true)

        // R2.b (neg): When auto-hide or full-screen leaves < 24 pt top inset, statusBarItem alone must stay .hidden!
        let autoHiddenExternal = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440))
        #expect(MenuBarPresence.read([ccItem, myOverlay], displays: [autoHiddenExternal]) == [.hidden])
    }
}
