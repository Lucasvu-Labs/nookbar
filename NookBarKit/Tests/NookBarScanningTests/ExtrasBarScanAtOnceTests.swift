import ApplicationServices
import Foundation
import NookBarScannerInterface
import NookBarScanning
import Testing

/// An app as `ConcurrentAccessibility` shows it: how its extras bar answers and after how long, its items, and how long
/// each item's attributes take, in real time.
private struct TimedApp: Sendable {
    var bar: AXError = .success
    var barTime: Duration = .zero
    var items: [ElementAttributes] = []
    var itemTime: Duration = .zero
}

/// Accessibility for scans that read several apps at once: it waits in real time and notes how long its waits really
/// took, counts the extras bar reads that run at once, notes when each began and, given a gate, holds each bar read until
/// `gate` reads have begun or 2 s have passed.
private final class ConcurrentAccessibility: AccessibilityReading, @unchecked Sendable {
    typealias Element = (pid: Int32, item: Int?)

    private let apps: [Int32: TimedApp]
    private let gate: Int
    private let gateOpen = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var trust: [Bool]
    private var running = 0
    private var arrived = 0
    private var most = 0
    private var gateTimedOutAt = false
    private var starts: [Int32: ContinuousClock.Instant] = [:]
    private var asked: Duration = .zero
    private var waited: Duration = .zero

    init(apps: [Int32: TimedApp], trust: [Bool] = [true], gate: Int = 0) {
        self.apps = apps
        self.trust = trust
        self.gate = gate
    }

    /// The most extras bar reads that ran at the same time.
    var mostAtOnce: Int { lock.withLock { most } }
    /// Whether a read waited 2 s at the gate without `gate` reads beginning.
    var gateTimedOut: Bool { lock.withLock { gateTimedOutAt } }
    /// How many times as long as asked its waits took in all, about 1 where threads wake on time.
    var waitStretch: Double { lock.withLock { asked > .zero ? waited / asked : 1 } }

    /// When the read of this app's extras bar began, if it did.
    func barStart(of processIdentifier: Int32) -> ContinuousClock.Instant? {
        lock.withLock { starts[processIdentifier] }
    }

    func isTrusted() -> Bool {
        lock.withLock { trust.count > 1 ? trust.removeFirst() : trust.first ?? false }
    }

    func extrasBar(of processIdentifier: Int32) -> AccessibilityAnswer<Element> {
        let app = apps[processIdentifier] ?? TimedApp(bar: .noValue)
        let opensGate = lock.withLock {
            running += 1
            most = max(most, running)
            starts[processIdentifier] = .now
            arrived += 1
            return arrived == gate
        }
        defer { lock.withLock { running -= 1 } }
        if gate > 0 {
            if opensGate {
                for _ in 0..<gate { gateOpen.signal() }
            }
            if gateOpen.wait(timeout: .now() + 2) == .timedOut {
                lock.withLock { gateTimedOutAt = true }
            }
        }
        pause(app.barTime)
        return app.bar == .success ? .value((processIdentifier, nil)) : .error(app.bar)
    }

    func children(of bar: Element) -> AccessibilityAnswer<[Element]> {
        .value((0..<(apps[bar.pid]?.items.count ?? 0)).map { (bar.pid, $0) })
    }

    func attributes(of element: Element) -> AccessibilityAnswer<ElementAttributes> {
        let app = apps[element.pid] ?? TimedApp()
        pause(app.itemTime)
        return .value(app.items[element.item ?? 0])
    }

    private func pause(_ duration: Duration) {
        guard duration > .zero else { return }
        let start = ContinuousClock.now
        Thread.sleep(forTimeInterval: duration / .seconds(1))
        let took = start.duration(to: .now)
        lock.withLock {
            asked += duration
            waited += took
        }
    }
}

extension ExtrasBarScanTests {
    /// R1 of SPEC-FURL-2026-11-22-005: NookBarScanner reads up to four apps at once, each app in turn, and answers in the
    /// order asked. In real time, one test after another, since the reads wait for real.
    @Suite("Four apps at once", .serialized)
    struct FourAtOnce {
        private func item(_ title: String) -> ElementAttributes {
            ElementAttributes(title: title, frame: ElementFrame(x: 0, y: 3.5, width: 24, height: 24))
        }

        private func scan(_ accessibility: ConcurrentAccessibility, _ pids: [Int32]) -> ScanReply {
            ExtrasBarScan(reader: accessibility).scan(pids)
        }

        @Test("a scan reads up to four apps at once")
        func constant() {
            #expect(ExtrasBarScan<SystemAccessibility>.concurrentReads == 4)
        }

        @Test("R1.a: four apps whose bar reads wait for one another are all read")
        func fourAtOnce() {
            var apps: [Int32: TimedApp] = [:]
            for pid in Int32(1)...4 {
                apps[pid] = TimedApp(items: [item("\(pid)")])
            }
            let accessibility = ConcurrentAccessibility(apps: apps, gate: 4)
            let reply = scan(accessibility, [1, 2, 3, 4])
            #expect(!accessibility.gateTimedOut)
            #expect(reply.apps.map(\.outcome) == [.read, .read, .read, .read])
            #expect(reply.apps.map(\.processIdentifier) == [1, 2, 3, 4])
        }

        @Test("R1.h: as many reads run at once as asked for, more than this Mac has processors")
        func asManyAsAskedFor() {
            let count = ProcessInfo.processInfo.activeProcessorCount + 2
            var apps: [Int32: TimedApp] = [:]
            for pid in Int32(1)...Int32(count) {
                apps[pid] = TimedApp(items: [item("\(pid)")])
            }
            let accessibility = ConcurrentAccessibility(apps: apps, gate: count)
            let reply = ExtrasBarScan(reader: accessibility, readsAtOnce: count).scan(Array(1...Int32(count)))
            #expect(!accessibility.gateTimedOut)
            #expect(reply.apps.map(\.outcome) == Array(repeating: .read, count: count))
        }

        @Test("R1.b: never more than four reads at once, and the apps in the order asked", .tags(.negative))
        func neverMoreThanFour() {
            var apps: [Int32: TimedApp] = [:]
            for pid in Int32(1)...12 {
                apps[pid] = TimedApp(barTime: .milliseconds(5), items: [item("\(pid)")])
            }
            let accessibility = ConcurrentAccessibility(apps: apps)
            let reply = scan(accessibility, Array(1...12))
            #expect(accessibility.mostAtOnce <= 4)
            #expect(reply.apps.map(\.processIdentifier) == Array(1...12))
            #expect(reply.apps.map(\.outcome) == Array(repeating: .read, count: 12))
            #expect(reply.apps.map { $0.elements.first?.title } == (1...12).map { "\($0)" })
        }

        @Test("R1.c: of 49 apps one hangs and 48 answer in 12 ms; none is cut off, and the scan takes under 400 ms")
        func oneHangCutsOffNone() throws {
            var apps: [Int32: TimedApp] = [:]
            for pid in Int32(1)...49 {
                apps[pid] = TimedApp(barTime: .milliseconds(12), items: [item("\(pid)")])
            }
            apps[13] = TimedApp(bar: .cannotComplete, barTime: .milliseconds(100))
            let accessibility = ConcurrentAccessibility(apps: apps)
            let start = ContinuousClock.now
            let reply = scan(accessibility, Array(1...49))
            let took = start.duration(to: .now)
            try #require(reply.apps.count == 49)
            #expect(reply.apps[12].outcome == .timedOut)
            // One app at a time takes 48 × 12 ms + 100 ms; four at once about 170 ms, or 230 ms while other tests run,
            // 345 ms with waits 1.5 times as long. That needs waits that end on time: on GitHub's macOS runner on
            // 2026-11-23 R1.b's three rounds of 5 ms took 105 ms, and the deadline cut off 16 apps here. Where the waits
            // took over 1.5 times as long as asked, the three are known issues.
            let stretch = accessibility.waitStretch
            withKnownIssue(
                "the waits took \(String(format: "%.1f", stretch)) times as long as asked", isIntermittent: true
            ) {
                #expect(reply.apps.filter { $0.outcome == .read }.count == 48)
                #expect(!reply.apps.contains { $0.outcome == .notReached })
                #expect(took < .milliseconds(400))
            } when: {
                stretch > 1.5
            }
        }

        @Test("R1.d: no read starts after the deadline, and every app not started is not reached", .tags(.negative))
        func deadline() {
            var apps: [Int32: TimedApp] = [:]
            for pid in Int32(1)...40 {
                apps[pid] = TimedApp(bar: .noValue, barTime: .milliseconds(60))
            }
            let accessibility = ConcurrentAccessibility(apps: apps)
            let start = ContinuousClock.now
            let reply = scan(accessibility, Array(1...40))
            #expect(reply.apps.count == 40)
            #expect(reply.apps.contains { $0.outcome == .notReached })
            for app in reply.apps {
                if let began = accessibility.barStart(of: app.processIdentifier) {
                    // A read checked before the deadline may begin a moment after it on a busy machine; a read that no
                    // check stopped would begin with the tenth round, at 540 ms.
                    #expect(start.duration(to: began) < .milliseconds(530))
                    #expect(app.outcome == .noExtrasBar)
                } else {
                    #expect(app.outcome == .notReached)
                }
            }
        }

        @Test(
            "R1.e: 600 elements read at once keep the first 512 in the order asked, as one at a time does",
            .tags(.negative))
        func cap() throws {
            let many = (0..<600).map { item("\($0)") }
            let apps: [Int32: TimedApp] = [1: TimedApp(items: [item("first")]), 2: TimedApp(items: many)]
            let reply = scan(ConcurrentAccessibility(apps: apps), [1, 2])
            try #require(reply.apps.count == 2)
            #expect(reply.apps[0].elements.map(\.title) == ["first"])
            #expect(reply.apps[1].elements.map(\.title) == (0..<511).map { "\($0)" })
            #expect(reply.droppedElements == 89)
        }

        @Test(
            "R1.f: the scanner loses its trust as app 2 refuses: app 1 as read, the rest not trusted", .tags(.negative))
        func trustLost() {
            let apps: [Int32: TimedApp] = [
                1: TimedApp(items: [item("1")]), 2: TimedApp(bar: .apiDisabled), 3: TimedApp(items: [item("3")]),
            ]
            let reply = scan(ConcurrentAccessibility(apps: apps, trust: [true, false]), [1, 2, 3])
            #expect(!reply.trusted)
            #expect(reply.apps.map(\.outcome) == [.read, .notTrusted, .notTrusted])
            #expect(reply.apps.first?.elements.map(\.title) == ["1"])
        }

        @Test("R1.g: an app read in full before the deadline keeps its items after one the deadline cut")
        func readAfterCut() {
            let apps: [Int32: TimedApp] = [
                1: TimedApp(items: (0..<30).map { item("\($0)") }, itemTime: .milliseconds(25)),
                2: TimedApp(barTime: .milliseconds(10), items: [item("2")]),
            ]
            let reply = scan(ConcurrentAccessibility(apps: apps), [1, 2])
            #expect(reply.apps.map(\.outcome) == [.notReached, .read])
            #expect(reply.apps.last?.elements.map(\.title) == ["2"])
        }
    }
}
