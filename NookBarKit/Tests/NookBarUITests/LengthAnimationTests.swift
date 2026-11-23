import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The dividers' lengths along the spring, one step per display frame (HIDE-27, R11).
@Suite("Length animation")
struct LengthAnimationTests {
    @Test("at 60 Hz a change takes 13 or 14 steps and ends exactly at its length, then stops the display link")
    func sixtyHertz() {
        let bar = FakeMenuBar()
        let item = bar.make(.hiddenDivider, length: 1)
        let ticker = FakeTicker()
        let animation = LengthAnimation(ticker: ticker, reduceMotion: { false })
        var completions = 0
        animation.run([(item: item, length: 1080)]) { completions += 1 }
        // The first step is written at once, so the first length of a change waits for no display frame (R7 of
        // slice 7).
        #expect(item.lengths.count == 1)
        #expect(item.lengths.allSatisfy { $0 > 1 && $0 < 1080 })
        var frame = 0
        while ticker.isRunning && frame < 100 {
            ticker.tick(100 + Double(frame) / 60)
            frame += 1
        }
        #expect((13...14).contains(item.lengths.count))
        #expect(item.lengths.last == 1080)
        #expect(item.lengths == item.lengths.sorted())
        #expect(completions == 1)
        #expect(!ticker.isRunning)
        #expect(!animation.isRunning)
    }

    @Test("a second change replaces the first and starts from the length the first reached", .tags(.negative))
    func secondChange() throws {
        let bar = FakeMenuBar()
        let item = bar.make(.hiddenDivider, length: 1)
        let ticker = FakeTicker()
        let animation = LengthAnimation(ticker: ticker, reduceMotion: { false })
        var first = 0
        var second = 0
        animation.run([(item: item, length: 1080)]) { first += 1 }
        for frame in 0..<6 {
            ticker.tick(Double(frame) / 60)
        }
        let reached = try #require(item.lengths.last)
        #expect(reached > 1 && reached < 1080)
        animation.run([(item: item, length: 1)]) { second += 1 }
        ticker.tick(1)
        ticker.tick(1 + 1.0 / 60)
        let next = try #require(item.lengths.last)
        #expect(next < reached && next > 1)
        for frame in 2..<30 {
            ticker.tick(1 + Double(frame) / 60)
        }
        #expect(item.lengths.last == 1)
        #expect(first == 0)
        #expect(second == 1)
    }

    @Test("with Reduce Motion on, the length is set in one step", .tags(.negative))
    func reduceMotion() {
        let bar = FakeMenuBar()
        let item = bar.make(.hiddenDivider, length: 1)
        let ticker = FakeTicker()
        let animation = LengthAnimation(ticker: ticker, reduceMotion: { true })
        var completions = 0
        animation.run([(item: item, length: 1080)]) { completions += 1 }
        #expect(item.lengths == [1080])
        #expect(completions == 1)
        #expect(ticker.starts == 0)
    }

    @Test("the first step is written at once and every write is announced: a shortcut's latency ends there (R7)")
    func frames() {
        let bar = FakeMenuBar()
        let item = bar.make(.hiddenDivider, length: 1)
        let ticker = FakeTicker()
        let animation = LengthAnimation(ticker: ticker, reduceMotion: { false })
        var frames = 0
        animation.onFrame = { frames += 1 }
        animation.run([(item: item, length: 1080)]) {}
        #expect(frames == 1)
        #expect(item.lengths == [1 + 1079 * SpringCurve.dividers.progress(at: 1.0 / 60)])
        // The first display frame takes the place of the step already written: it writes and announces nothing.
        ticker.tick(100)
        #expect(frames == 1)
        #expect(item.lengths.count == 1)
        ticker.tick(100 + 1.0 / 60)
        #expect(frames == 2)
        let second = 1 + 1079 * SpringCurve.dividers.progress(at: 2.0 / 60)
        #expect(abs((item.lengths.last ?? 0) - second) < 1e-6)
        let instant = LengthAnimation(ticker: FakeTicker(), reduceMotion: { true })
        var instantFrames = 0
        instant.onFrame = { instantFrames += 1 }
        instant.run([(item: item, length: 1)]) {}
        #expect(instantFrames == 1)
    }

    @Test("cancel stops an active spring immediately without firing completion (SPEC-002 R3)")
    func cancelStopsWithoutCompletion() throws {
        let bar = FakeMenuBar()
        let item = bar.make(.hiddenDivider, length: 1)
        let ticker = FakeTicker()
        let animation = LengthAnimation(ticker: ticker, reduceMotion: { false })
        var completions = 0
        animation.run([(item: item, length: 1080)]) { completions += 1 }
        ticker.tick(100)
        ticker.tick(100 + 1.0 / 60)
        let reached = try #require(item.lengths.last)
        #expect(reached > 1 && reached < 1080)
        animation.cancel()
        #expect(!ticker.isRunning)
        #expect(!animation.isRunning)
        #expect(completions == 0)
        let countAfterCancel = item.lengths.count
        ticker.tick(100 + 2.0 / 60)
        #expect(item.lengths.count == countAfterCancel)
        #expect(completions == 0)
    }
}

/// The zones the user opened close on their own (HIDE-04, R6).
@Suite("Auto-collapser")
struct AutoCollapserTests {
    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    @Test("with the pointer off the bar and no menu open, it collapses once after the delay")
    func collapses() async {
        let time = FakeTime()
        let collapser = AutoCollapser(
            sleep: { try await time.sleep($0) }, pointerInMenuBar: { false }, menuOpen: { false })
        var collapses = 0
        collapser.onCollapse = { collapses += 1 }
        collapser.start(after: .seconds(5))
        #expect(await wait { collapses == 1 })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(collapses == 1)
        #expect(time.sleeps == [.seconds(5)])
        #expect(!collapser.isWaiting)
    }

    @Test("the pointer in the bar or an open menu makes it ask again every 2 s", .tags(.negative))
    func waits() async {
        let time = FakeTime()
        let pointer = FakePointer()
        pointer.inMenuBar = true
        var menuOpen = false
        let collapser = AutoCollapser(
            sleep: { try await time.sleep($0) }, pointerInMenuBar: { pointer.inMenuBar }, menuOpen: { menuOpen })
        var collapses = 0
        collapser.onCollapse = { collapses += 1 }
        collapser.start(after: .seconds(5))
        #expect(await wait { time.sleeps.count >= 3 })
        let firstSleeps: [Duration] = [.seconds(5), .seconds(2), .seconds(2)]
        #expect(Array(time.sleeps.prefix(3)) == firstSleeps)
        pointer.inMenuBar = false
        menuOpen = true
        let asked = time.sleeps.count
        #expect(await wait { time.sleeps.count > asked + 2 })
        #expect(collapses == 0)
        menuOpen = false
        #expect(await wait { collapses == 1 })
    }

    @Test("a cancelled wait never collapses", .tags(.negative))
    func cancelled() async {
        let collapser = AutoCollapser(
            sleep: { try await Task.sleep(for: $0) }, pointerInMenuBar: { false }, menuOpen: { false })
        var collapses = 0
        collapser.onCollapse = { collapses += 1 }
        collapser.start(after: .milliseconds(30))
        collapser.cancel()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(collapses == 0)
    }

    @Test("after a real sleep it decides and collapses on the main thread")
    func mainThreadWithRealSleep() async {
        let collapser = AutoCollapser(
            sleep: { try await Task.sleep(for: $0) }, pointerInMenuBar: { false }, menuOpen: { false })
        var threads: [Bool] = []
        collapser.onCollapse = { threads.append(Thread.isMainThread) }
        collapser.start(after: .milliseconds(10))
        #expect(await wait { threads.count == 1 })
        #expect(threads == [true])
    }
}

/// The real ticker without a display link, as with no main screen, or a display that stops refreshing because the
/// first step changed nothing on it (R11.d; 2 of 6 Debug runs on 2026-11-08 ticked once and stopped).
@Suite("Display link ticker")
struct DisplayLinkTickerTests {
    final class Times {
        var all: [Double] = []
    }

    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    @Test("with no display link the fallback timer still calls back, in order, until stopped")
    func timerWithoutDisplayLink() async {
        let ticker = DisplayLinkTicker(screen: { nil })
        let times = Times()
        ticker.start { times.all.append($0) }
        // At 30 Hz five calls take about 170 ms, but the rate is not checked: GitHub's macOS runner ends short waits
        // late. There on 2026-11-23, with no other test running, 300 ms gave three calls, and the 5 ms waits of
        // ExtrasBarScanAtOnceTests' R1.b took about 35 ms.
        #expect(await wait(seconds: 5) { times.all.count >= 5 })
        #expect(times.all == times.all.sorted())
        ticker.stop()
        let count = times.all.count
        try? await Task.sleep(for: .milliseconds(100))
        #expect(times.all.count == count)
    }

    @Test("R6.b of slice 11: a ticker that asks for its display's full rate gives its link that rate, 120 on ProMotion")
    @MainActor
    func fullRate() throws {
        let screen = try #require(NSScreen.screens.max { $0.maximumFramesPerSecond < $1.maximumFramesPerSecond })
        let rate = Float(screen.maximumFramesPerSecond)
        let full = DisplayLinkTicker(screen: { screen }, fullRate: true)
        full.start { _ in }
        defer { full.stop() }
        #expect(full.linkRateRange?.preferred == rate)
        #expect(full.linkRateRange?.maximum == rate)
        // The zones' ticker leaves the rate to macOS, as slices 4 to 10 did.
        let plain = DisplayLinkTicker(screen: { screen })
        plain.start { _ in }
        defer { plain.stop() }
        #expect(plain.linkRateRange?.preferred != rate || rate == 0 || plain.linkRateRange == .default)
    }

    @Test("a change the timer alone carries ends exactly at its length")
    func changeEndsWithoutDisplayLink() async {
        let bar = FakeMenuBar()
        let item = bar.make(.hiddenDivider, length: 1)
        let animation = LengthAnimation(ticker: DisplayLinkTicker(screen: { nil }), reduceMotion: { false })
        let times = Times()
        animation.run([(item: item, length: 1080)]) { times.all.append(item.length) }
        let end = ContinuousClock.now.advanced(by: .seconds(1))
        while times.all.isEmpty, ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(times.all == [1080])
        #expect(!animation.isRunning)
    }
}
