import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// A change of style fades the new look in over the old one, a frame at a time (STYLE-07; R6, Q8 of slice 11).
@MainActor
@Suite("Style transition")
struct StyleTransitionTests {
    private let first = OverlayLook(
        style: MenuBarStyle(fill: .solid(StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6))), barHeight: 30,
        darkBar: true)
    private let second = OverlayLook(
        style: MenuBarStyle(fill: .gradient(.black, .white), cornerRadius: 8), barHeight: 30, darkBar: true)

    private func rig() -> (panel: StyleOverlayPanel, ticker: FakeTicker) {
        let ticker = FakeTicker()
        let panel = StyleOverlayPanel(level: 24, makeTicker: { ticker })
        panel.place(ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        panel.apply(first, animated: false)
        return (panel, ticker)
    }

    @Test("R8.a, R6: an animated change writes its first step at once, then fades over 0.25 s and stops its ticker")
    func fades() throws {
        let (panel, ticker) = rig()
        #expect(ticker.starts == 0)
        panel.apply(second, animated: true)
        #expect(panel.isTransitioning)
        #expect(ticker.starts == 1)
        let incoming = try #require(panel.incoming)
        #expect(incoming.alphaValue > 0)
        #expect(panel.drawn?.look == first)
        ticker.tick(10.0)
        ticker.tick(10.1)
        #expect(incoming.alphaValue > 0.3 && incoming.alphaValue < 1)
        ticker.tick(10.3)
        #expect(!panel.isTransitioning)
        #expect(!ticker.isRunning)
        #expect(panel.drawn?.look == second)
        #expect(panel.incoming == nil)
        #expect(panel.drawn?.alphaValue == 1)
    }

    @Test("R6.a: the same look again changes nothing and starts no display link", .tags(.negative))
    func sameLook() {
        let (panel, ticker) = rig()
        panel.apply(first, animated: true)
        #expect(ticker.starts == 0)
        #expect(!panel.isTransitioning)
    }

    @Test("a change made at once replaces the drawn look with no ticker")
    func atOnce() {
        let (panel, ticker) = rig()
        panel.apply(second, animated: false)
        #expect(ticker.starts == 0)
        #expect(panel.drawn?.look == second)
        #expect(panel.incoming == nil)
    }

    @Test("a second change during a fade ends the first at its look and fades to the new one")
    func secondChange() {
        let (panel, ticker) = rig()
        panel.apply(second, animated: true)
        ticker.tick(10.0)
        var third = first
        third.style.borderWidth = 2
        panel.apply(third, animated: true)
        #expect(panel.drawn?.look == second)
        #expect(panel.incoming?.look == third)
        ticker.tick(20.0)
        ticker.tick(20.3)
        #expect(panel.drawn?.look == third)
        #expect(!panel.isTransitioning)
    }

    @Test("closing during a fade stops the ticker", .tags(.negative))
    func closeStops() {
        let (panel, ticker) = rig()
        panel.apply(second, animated: true)
        panel.close()
        #expect(!ticker.isRunning)
        #expect(!panel.isTransitioning)
    }

    @Test("R6.b: the bench's fade runs for its duration on the ticker it is given, then returns")
    func bench() async {
        let (panel, _) = rig()
        let benchTicker = FakeTicker()
        let run = Task { @MainActor in await panel.benchTransition(duration: 1, ticker: benchTicker) }
        await Task.yield()
        #expect(benchTicker.starts == 1)
        benchTicker.tick(5.0)
        benchTicker.tick(5.5)
        #expect(panel.isTransitioning)
        benchTicker.tick(6.1)
        await run.value
        #expect(!panel.isTransitioning)
        #expect(!benchTicker.isRunning)
    }
}
