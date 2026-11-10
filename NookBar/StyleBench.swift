#if DEBUG || NOOKBAR_MEASURE
    import AppKit
    import NookBarCore
    import NookBarPlatform
    import NookBarUI
    import os

    /// `make measure` (STYLE-07; R6.b, R6.d, R6.e of slice 11; Debug and measure builds only): `-NookBarStyleBench run`
    /// fades each overlay to a slightly different look over 1 s, one display after another, on a display link of the
    /// overlay's own display, and logs the 95th percentile of the intervals between that link's time stamps (the first
    /// left out) with the display's nominal interval and the budget, 1.25 times it. `slow` blocks the main thread 25 ms
    /// at each tick, as a slow draw would, to see the check fail. A display whose link ticks fewer than half its nominal
    /// frames is measured once more (finding 20); slow frames are not. Nothing is saved.
    @MainActor
    enum StyleBench {
        static let duration = 1.0
        static let factor = 1.25
        static let slowBlock: useconds_t = 25_000

        private static var started = false

        /// Starts the bench once, a second after the overlays were made.
        static func startOnce(style: StyleController) {
            guard !started, let value = UserDefaults.standard.string(forKey: "NookBarStyleBench"),
                ["run", "slow"].contains(value)
            else { return }
            started = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                await run(style: style, slow: value == "slow")
            }
        }

        private static func run(style: StyleController, slow: Bool) async {
            let panels = style.overlayHosts.compactMap { $0 as? StyleOverlayPanel }.filter(\.isShown)
            let startLine = "Style bench started: \(panels.count) overlays, slow \(slow ? "yes" : "no")"
            NookBarLog.style.notice("\(startLine, privacy: .public)")
            let screens = NSScreen.screens
            for panel in panels {
                guard let screen = panel.screen else { continue }
                let rate = max(screen.maximumFramesPerSecond, 1)
                var ticks = await ticks(of: panel, on: screen, slow: slow)
                if ticks.count < rate / 2 {
                    NookBarLog.style.notice("Style bench: \(ticks.count) ticks of \(rate); measuring again")
                    ticks = await Self.ticks(of: panel, on: screen, slow: slow)
                }
                let intervals = zip(ticks.dropFirst(), ticks.dropFirst(2)).map { ($1 - $0) * 1000 }
                let nominal = 1000 / Double(rate)
                let p95 = percentile95(intervals)
                let index = (screens.firstIndex(of: screen) ?? 0) + 1
                let benchLine =
                    "Style bench: display \(index) of \(screens.count), \(rate) Hz, p95 "
                    + String(format: "%.1f", p95) + " ms, budget " + String(format: "%.1f", nominal * factor)
                    + " ms, ticks \(ticks.count)"
                NookBarLog.style.notice("\(benchLine, privacy: .public)")
            }
            NookBarLog.style.notice("Style bench finished")
        }

        /// The time stamps of the display link of `screen` while `panel` fades for `duration`.
        private static func ticks(of panel: StyleOverlayPanel, on screen: NSScreen, slow: Bool) async -> [Double] {
            let ticker = DisplayLinkTicker(screen: { screen }, fullRate: true)
            var times: [Double] = []
            ticker.onLinkTick = { time in
                times.append(time)
                if slow {
                    usleep(slowBlock)
                }
            }
            await panel.benchTransition(duration: duration, ticker: ticker)
            ticker.onLinkTick = nil
            return times
        }

        /// The 95th percentile of `values`, the nearest rank; 0 for none.
        static func percentile95(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            guard !sorted.isEmpty else { return 0 }
            let rank = Int((0.95 * Double(sorted.count)).rounded(.up)) - 1
            return sorted[min(max(rank, 0), sorted.count - 1)]
        }
    }
#endif
