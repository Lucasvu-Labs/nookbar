import NookBarCore
import Testing

@Suite("Delegated click")
struct DelegatedClickTests {
    private typealias Fixture = SecondaryBarFixture

    /// The 2560 pt main display with its 30 pt bar, and the built-in display right of it.
    private let displays = [
        DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410)),
        DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 950), safeAreaTop: 32),
    ]

    private func reading(h1 frame: ScreenRect) -> MenuBarReading {
        Fixture.reading(
            Fixture.items.map { item in
                guard item.reading.bundleIdentifier == "com.example.h1" else { return item }
                var moved = item
                moved.reading.frame = frame
                return moved
            })
    }

    @Test("the click goes to the centre of the item's frame in the reading taken after the lease (R3.a)")
    func centre() {
        let target = DelegatedClick.target(
            of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 1500, y: 3, width: 24, height: 24)),
            displays: displays, menusEnd: 700)
        #expect(target == .success(ScreenPoint(x: 1512, y: 15)))
    }

    @Test("an item the reading lacks, or without area, gets no click", .tags(.negative))
    func notThere() {
        #expect(
            DelegatedClick.target(of: Fixture.key("zz"), in: Fixture.reading(), displays: displays, menusEnd: nil)
                == .failure(.notInReading))
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 1500, y: 3, width: 0, height: 24)),
                displays: displays, menusEnd: nil) == .failure(.offMenuBar))
    }

    @Test("an item off the main display's menu bar gets no click", .tags(.negative))
    func offTheMenuBar() {
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 1500, y: 500, width: 24, height: 24)),
                displays: displays, menusEnd: nil) == .failure(.offMenuBar))
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 3000, y: 3, width: 24, height: 24)),
                displays: displays, menusEnd: nil) == .failure(.offMenuBar))
    }

    @Test("an item left of the app menus' end gets no click", .tags(.negative))
    func underTheMenus() {
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 1500, y: 3, width: 24, height: 24)),
                displays: displays, menusEnd: 1510) == .failure(.underMenus))
    }

    @Test("an item behind the notch gets no click", .tags(.negative))
    func underTheNotch() {
        let notched = [
            DisplayMetrics(
                frame: ScreenRect(x: 0, y: 0, width: 1512, height: 982),
                visibleFrame: ScreenRect(x: 0, y: 0, width: 1512, height: 950), safeAreaTop: 32,
                auxiliaryTopLeftArea: ScreenRect(x: 0, y: 950, width: 663.5, height: 32),
                auxiliaryTopRightArea: ScreenRect(x: 848.5, y: 950, width: 663.5, height: 32))
        ]
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 700, y: 3, width: 24, height: 24)),
                displays: notched, menusEnd: 300) == .failure(.underNotch))
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 900, y: 3, width: 24, height: 24)),
                displays: notched, menusEnd: 300) == .success(ScreenPoint(x: 912, y: 15)))
    }
}

@Suite("Menu watch")
struct MenuWatchTests {
    /// Reads every 200 ms from 0.2 s, with a menu window open while `open` says so, until the watch ends.
    private func run(open: (Double) -> Bool, until limit: Double = 80) -> (step: MenuWatch.Step, at: Double)? {
        var watch = MenuWatch()
        var tenths = 2
        while Double(tenths) / 10 <= limit {
            let elapsed = Double(tenths) / 10
            let step = watch.read(menuOpen: open(elapsed), elapsed: .milliseconds(tenths * 100))
            if step != .wait {
                return (step, elapsed)
            }
            tenths += 2
        }
        return nil
    }

    @Test("a menu shown at 0.2 s and gone by 3.2 s ends the lease at 3.4 s, within 0.4 s (R4.a)")
    func menuCloses() {
        let end = run(open: { $0 <= 3.0 })
        #expect(end?.step == .end(.menuClosed))
        #expect(end?.at == 3.4)
    }

    @Test("with no pop-up window at all, the lease ends after 8 s (R4.b)", .tags(.negative))
    func noMenu() {
        let end = run(open: { _ in false })
        #expect(end?.step == .end(.noMenu))
        #expect(end?.at == 8.0)
    }

    @Test("a pop-up window that never goes ends the lease 60 s after it showed (R4.c)", .tags(.negative))
    func menuStays() {
        let end = run(open: { $0 >= 0.4 })
        #expect(end?.step == .end(.timeLimit))
        #expect(end?.at == 60.4)
    }

    @Test("one read without the window, as between a menu and its submenu, does not end the lease", .tags(.negative))
    func flicker() {
        let end = run(open: { $0 <= 2.0 || ($0 >= 2.4 && $0 <= 4.0) })
        #expect(end?.step == .end(.menuClosed))
        #expect(end?.at == 4.4)
    }
}
