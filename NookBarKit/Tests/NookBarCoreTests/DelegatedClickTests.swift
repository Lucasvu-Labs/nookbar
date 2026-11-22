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

    /// The built-in display alone, its notch from x 663.5 to 848.5.
    private static let builtInOnly = [
        DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 1512, height: 950), safeAreaTop: 32,
            auxiliaryTopLeftArea: ScreenRect(x: 0, y: 950, width: 663.5, height: 32),
            auxiliaryTopRightArea: ScreenRect(x: 848.5, y: 950, width: 663.5, height: 32))
    ]

    @Test("an item behind the notch gets no click", .tags(.negative))
    func underTheNotch() {
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 700, y: 3, width: 24, height: 24)),
                displays: Self.builtInOnly, menusEnd: 300) == .failure(.underNotch))
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 900, y: 3, width: 24, height: 24)),
                displays: Self.builtInOnly, menusEnd: 300) == .success(ScreenPoint(x: 912, y: 15)))
    }

    @Test("R3.b of SPEC-FURL-2026-11-22-003: an item within 48 pt left of the notch gets no click")
    func leftOfTheNotch() {
        #expect(
            DelegatedClick.target(
                of: Fixture.key("h1"), in: reading(h1: ScreenRect(x: 620, y: 3, width: 24, height: 24)),
                displays: Self.builtInOnly, menusEnd: 300) == .failure(.underNotch))
    }
}

/// The click on the display that holds the item (R1 of SPEC-FURL-2026-11-19-004): the second display's bar spans Quartz
/// y 458 to 490, and its notched copy's notch x 3223.5 to 3408.5.
@Suite("Delegated click on the display that holds the item")
struct DelegatedClickOnAnyDisplayTests {
    private typealias Fixture = SecondaryBarFixture

    private let plain = [
        DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410)),
        DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 950), safeAreaTop: 32),
    ]

    private let notched = [
        DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410)),
        DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 0, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 0, width: 1512, height: 950), safeAreaTop: 32,
            auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 950, width: 663.5, height: 32),
            auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 950, width: 663.5, height: 32)),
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

    private func h1(atX x: Double, y: Double = 461) -> MenuBarReading {
        reading(h1: ScreenRect(x: x, y: y, width: 24, height: 24))
    }

    @Test("R1.a: an item on the second display's bar is clicked at its centre there")
    func secondDisplay() {
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3000), displays: plain, menusEnd: 2800)
                == .success(ScreenPoint(x: 3012, y: 473)))
    }

    @Test("R1.b: on a notched second display, an item over the notch gets no click and one right of it does")
    func secondDisplayNotch() {
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3300), displays: notched, menusEnd: 3000)
                == .failure(.underNotch))
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3500), displays: notched, menusEnd: 3000)
                == .success(ScreenPoint(x: 3512, y: 473)))
    }

    @Test(
        "R3.a, R3.c of SPEC-FURL-2026-11-22-003: an item within 48 pt right of the notch gets no click, one past it does"
    )
    func besideTheNotch() {
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3420), displays: notched, menusEnd: 3000)
                == .failure(.underNotch))
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3460), displays: notched, menusEnd: 3000)
                == .success(ScreenPoint(x: 3472, y: 473)))
    }

    @Test("R3.d of SPEC-FURL-2026-11-22-003: on a display without a notch the same item is clicked", .tags(.negative))
    func besideNoNotch() {
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3420), displays: plain, menusEnd: 3000)
                == .success(ScreenPoint(x: 3432, y: 473)))
    }

    @Test("R3.e of SPEC-FURL-2026-11-22-003: the icon rule gets no frame within 48 pt of the notch")
    func noPictureBesideTheNotch() {
        let beside = ScreenRect(x: 3420, y: 461, width: 24, height: 24)
        #expect(
            IconCheck.frame(of: Fixture.key("h1"), in: reading(h1: beside), displays: notched, menusEnd: nil) == nil)
        let clear = ScreenRect(x: 3500, y: 461, width: 24, height: 24)
        #expect(
            IconCheck.frame(of: Fixture.key("h1"), in: reading(h1: clear), displays: notched, menusEnd: nil) == clear)
    }

    @Test("R1.c: points on no bar get no click, as before", .tags(.negative))
    func onNoBar() {
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 1500, y: 500), displays: plain, menusEnd: nil)
                == .failure(.offMenuBar))
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3000, y: 3), displays: plain, menusEnd: nil)
                == .failure(.offMenuBar))
    }

    @Test("R1.d: with the menus' end on the first display, an item on an unnotched second display counts as under them")
    func unnotchedSecondMenusElsewhere() {
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3000), displays: plain, menusEnd: 700)
                == .failure(.underMenus))
    }

    @Test(
        "R1.g: on the first display, a menus' end on the second display puts its items under the menus, as before",
        .tags(.negative))
    func firstDisplayMenusElsewhere() {
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 1500, y: 3), displays: plain, menusEnd: 3000)
                == .failure(.underMenus))
    }

    @Test("R1.h: on a notched second display, a menus' end elsewhere counts as the notch's right edge")
    func notchedSecondMenusElsewhere() {
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3500), displays: notched, menusEnd: 700)
                == .success(ScreenPoint(x: 3512, y: 473)))
        #expect(
            DelegatedClick.target(of: Fixture.key("h1"), in: h1(atX: 3100), displays: notched, menusEnd: 700)
                == .failure(.underMenus))
    }

    @Test("R1.f: an item on the second display's bar, clear of its notch, gets a picture's frame")
    func pictureOnTheSecondDisplay() {
        let frame = ScreenRect(x: 3500, y: 461, width: 24, height: 24)
        #expect(
            IconCheck.frame(of: Fixture.key("h1"), in: reading(h1: frame), displays: notched, menusEnd: nil) == frame)
    }

    @Test("R3: a reading's note names its outcome, the display's place and x, in numbers only")
    func readingNote() {
        #expect(
            DelegatedClick.ReadingNote(outcome: "placed", display: DisplayPosition(index: 2, count: 2), x: 3500).logLine
                == "Delegated click reading: placed on display 2 of 2 at x 3500")
        #expect(
            DelegatedClick.ReadingNote(outcome: "not-in-reading").logLine == "Delegated click reading: not-in-reading")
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
