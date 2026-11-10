import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// One check of an icon-changed rule (RULE-08; R2 of slice 14) over a bar, a grant and pictures the test gives.
@MainActor
@Suite("Icon checks")
struct IconCheckTests {
    /// A glyph, 64 grey levels, and the same glyph with a badge 16 bits away.
    static let glyph: [UInt8] = (0..<64).map { ($0 / 8 >= 2 && $0 / 8 <= 5 && $0 % 8 >= 2 && $0 % 8 <= 5) ? 20 : 230 }
    static let badged: [UInt8] = glyph.enumerated().map { index, gray in index / 8 < 5 && index % 8 >= 3 ? 60 : gray }

    final class Box {
        var on = true
        var granted = true
        var menuBarShown = true
        var menusEnd: Double?
        var displays = [BarFixture.main]
        var reading: MenuBarReading? = BarFixture.reading()
        var grays: [UInt8]? = IconCheckTests.glyph
        var captures: [ScreenRect] = []
        var reads = 0
    }

    static func source(_ box: Box) -> IconCheckSource {
        IconCheckSource(
            isOn: { box.on }, granted: { box.granted }, menuBarShown: { box.menuBarShown },
            read: {
                box.reads += 1
                return box.reading
            }, menusEnd: { box.menusEnd }, displays: { box.displays },
            grays: { frame in
                box.captures.append(frame)
                return box.grays
            })
    }

    /// An item the fixture's reading places on the visible part of the bar.
    static var visible: ItemKey { BarFixture.key("a") }

    @Test("R2.a: the first picture is kept, the same one again is no change, a badge is one")
    func changes() async throws {
        let box = Box()
        let source = Self.source(box)
        let first = await source.check(Self.visible, previous: nil)
        #expect(first.outcome == .first)
        let same = await source.check(Self.visible, previous: first.hash)
        #expect(same.outcome == .unchanged)
        box.grays = Self.badged
        let badge = await source.check(Self.visible, previous: same.hash)
        #expect(badge.outcome == .changed)
        #expect(box.captures.count == 3)
    }

    @Test("R2.b: the bar turning light or dark is no change", .tags(.negative))
    func tint() async throws {
        let box = Box()
        let source = Self.source(box)
        let first = await source.check(Self.visible, previous: nil)
        box.grays = Self.glyph.map { 255 - $0 }
        #expect(await source.check(Self.visible, previous: first.hash).outcome == .unchanged)
    }

    @Test("R2.c: without Screen Recording nothing is read or captured", .tags(.negative))
    func noScreenRecording() async {
        let box = Box()
        box.granted = false
        #expect(await Self.source(box).check(Self.visible, previous: nil).outcome == .needsScreenRecording)
        #expect(box.reads == 0)
        #expect(box.captures.isEmpty)
    }

    @Test("R2.f: an item off the bar in the reading is not captured and the last picture stays", .tags(.negative))
    func offBar() async throws {
        let box = Box()
        box.reading = BarFixture.reading(BarFixture.collapsedItems())
        let kept = try #require(IconHash(grays: Self.glyph))
        let result = await Self.source(box).check(BarFixture.key("h1"), previous: kept)
        #expect(result.outcome == .offBar)
        #expect(result.hash == kept)
        #expect(box.captures.isEmpty)
    }

    @Test("R2.d: an item of an app whose items are known only by their place waits", .tags(.negative))
    func waitsForName() async {
        let box = Box()
        let temporary = BarFixture.item("com.example.w", x: 1700, app: "W")
        box.reading = BarFixture.reading(BarFixture.leasedItems() + [temporary, temporary])
        let result = await Self.source(box).check(BarFixture.key("w"), previous: nil)
        #expect(result.outcome == .waitingForName)
        #expect(box.captures.isEmpty)
        #expect(IconCheckOutcome.waitingForName.logName == "waiting-for-name")
    }

    /// A 1512 pt main display whose notch spans x 700 to 860, as the fixture's items lie on its bar.
    static let notched = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 1512, height: 950), safeAreaTop: 32,
        auxiliaryTopLeftArea: ScreenRect(x: 0, y: 950, width: 700, height: 32),
        auxiliaryTopRightArea: ScreenRect(x: 860, y: 950, width: 652, height: 32))

    @Test(
        "R2: an item under the notch, under the front app's menus, or a menu bar not on screen gives no picture",
        .tags(.negative))
    func notOnTheBar() async throws {
        let kept = try #require(IconHash(grays: Self.glyph))
        let notch = Box()
        notch.displays = [Self.notched]
        // h2 lies at x 750 to 780, under the notch.
        let underNotch = await Self.source(notch).check(BarFixture.key("h2"), previous: kept)
        #expect(underNotch.outcome == .offBar && underNotch.hash == kept)
        #expect(notch.captures.isEmpty)
        let menus = Box()
        menus.menusEnd = 900
        #expect(await Self.source(menus).check(Self.visible, previous: kept).outcome == .offBar)
        #expect(menus.captures.isEmpty)
        let hidden = Box()
        hidden.menuBarShown = false
        #expect(await Self.source(hidden).check(Self.visible, previous: kept).outcome == .offBar)
        #expect(hidden.reads == 0 && hidden.captures.isEmpty)
    }

    @Test("R2.e: with Check Icon Changes off in settings.json nothing is read or captured", .tags(.negative))
    func switchedOff() async {
        let box = Box()
        box.on = false
        let result = await Self.source(box).check(Self.visible, previous: nil)
        #expect(result.outcome == .switchedOff)
        #expect(box.reads == 0 && box.captures.isEmpty)
        #expect(IconCheckOutcome.switchedOff.logName == "switched-off")
    }

    @Test("a reading without Accessibility says so and captures nothing", .tags(.negative))
    func noAccessibility() async {
        let box = Box()
        var scan = BarFixture.scan(BarFixture.items())
        scan.trusted = false
        box.reading = MenuBarReading(scan: scan, readAt: .now, readDate: Date())
        #expect(await Self.source(box).check(Self.visible, previous: nil).outcome == .needsAccessibility)
        #expect(box.captures.isEmpty)
        #expect(IconCheckOutcome.needsAccessibility.logName == "needs-accessibility")
    }
}
