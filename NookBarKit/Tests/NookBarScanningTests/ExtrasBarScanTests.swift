import ApplicationServices
import Foundation
import NookBarScannerInterface
import NookBarScanning
import Testing

/// A clock the fake moves forward by what each call costs.
private final class FakeClock: @unchecked Sendable {
    var instant = ContinuousClock.now

    func advance(_ duration: Duration) {
        instant = instant.advanced(by: duration)
    }
}

/// An app as the fake shows it to Accessibility: how its extras bar answers, after how long, and its items.
private struct FakeApp {
    var bar: AXError = .success
    var barCost: Duration = .milliseconds(5)
    var items: [ElementAttributes] = []
    var itemCost: Duration = .milliseconds(1)
}

/// Accessibility for tests: apps by process ID, a sequence of trust answers, and a count of the calls into apps.
private final class FakeAccessibility: AccessibilityReading {
    typealias Element = (pid: Int32, item: Int?)

    var apps: [Int32: FakeApp]
    var trust: [Bool]
    private(set) var calls = 0
    private(set) var trustReads = 0
    let clock: FakeClock

    init(apps: [Int32: FakeApp], trust: [Bool] = [true], clock: FakeClock) {
        self.apps = apps
        self.trust = trust
        self.clock = clock
    }

    func isTrusted() -> Bool {
        trustReads += 1
        return trust.count > 1 ? trust.removeFirst() : trust.first ?? false
    }

    func extrasBar(of processIdentifier: Int32) -> AccessibilityAnswer<Element> {
        calls += 1
        let app = apps[processIdentifier] ?? FakeApp(bar: .noValue)
        clock.advance(app.barCost)
        return app.bar == .success ? .value((processIdentifier, nil)) : .error(app.bar)
    }

    func children(of bar: Element) -> AccessibilityAnswer<[Element]> {
        calls += 1
        let count = apps[bar.pid]?.items.count ?? 0
        return .value((0..<count).map { (bar.pid, $0) })
    }

    func attributes(of element: Element) -> AccessibilityAnswer<ElementAttributes> {
        calls += 1
        let app = apps[element.pid] ?? FakeApp()
        clock.advance(app.itemCost)
        return .value(app.items[element.item ?? 0])
    }
}

@Suite("Extras bar scan")
struct ExtrasBarScanTests {
    private let clock = FakeClock()

    /// One app at a time: the fake clock adds up every call's cost one after another, as a single reader spends it. The
    /// reads of several apps at once are in `ExtrasBarScanTests.FourAtOnce`, in real time.
    private func scan(_ accessibility: FakeAccessibility, _ pids: [Int32]) -> ScanReply {
        let clock = clock
        return ExtrasBarScan(reader: accessibility, now: { clock.instant }, readsAtOnce: 1).scan(pids)
    }

    private func item(_ title: String? = nil, x: Double = 0) -> ElementAttributes {
        ElementAttributes(title: title, frame: ElementFrame(x: x, y: 3.5, width: 24, height: 24))
    }

    private func outcomes(_ reply: ScanReply) -> [ScannerOutcome] {
        reply.apps.map(\.outcome)
    }

    @Test("the constants: a 500 ms deadline and a 100 ms messaging timeout")
    func constants() {
        #expect(ExtrasBarScan<SystemAccessibility>.deadline == .milliseconds(500))
        #expect(ExtrasBarScan<SystemAccessibility>.messagingTimeout == .milliseconds(100))
    }

    @Test("of 30 apps one never answers: it times out, the 29 others are read, all within 700 ms")
    func oneHungApp() throws {
        var apps: [Int32: FakeApp] = [:]
        for pid in Int32(1)...30 {
            apps[pid] = FakeApp(items: [item("\(pid)")])
        }
        apps[12] = FakeApp(bar: .cannotComplete, barCost: .milliseconds(100))
        let start = clock.instant
        let reply = scan(FakeAccessibility(apps: apps, clock: clock), Array(1...30))
        #expect(reply.trusted)
        try #require(reply.apps.count == 30)
        #expect(reply.apps[11].outcome == .timedOut)
        #expect(reply.apps.filter { $0.outcome == .read }.count == 29)
        #expect(reply.apps.flatMap(\.elements).count == 29)
        #expect(start.duration(to: clock.instant) <= .milliseconds(700))
    }

    @Test("no read starts after the deadline: apps after it are not reached", .tags(.negative))
    func deadline() {
        var apps: [Int32: FakeApp] = [:]
        // Each app takes 125 ms, its bar 100 and its item 25, so 500 ms have passed just as the 4th is read.
        for pid in Int32(1)...8 {
            apps[pid] = FakeApp(barCost: .milliseconds(100), items: [item()], itemCost: .milliseconds(25))
        }
        let accessibility = FakeAccessibility(apps: apps, clock: clock)
        let reply = scan(accessibility, Array(1...8))
        #expect(outcomes(reply) == [.read, .read, .read, .read, .notReached, .notReached, .notReached, .notReached])
        #expect(accessibility.calls == 12)
    }

    @Test("an app whose items the deadline cuts off is not reached, and its items read so far are dropped")
    func deadlineMidApp() throws {
        let items = (0..<10).map { item("\($0)") }
        let apps: [Int32: FakeApp] = [
            1: FakeApp(barCost: .milliseconds(440), items: [item("a")]),
            2: FakeApp(items: items, itemCost: .milliseconds(20)),
            3: FakeApp(items: [item("c")]),
        ]
        let reply = scan(FakeAccessibility(apps: apps, clock: clock), [1, 2, 3])
        #expect(outcomes(reply) == [.read, .notReached, .notReached])
        try #require(reply.apps.count == 3)
        #expect(reply.apps[1].elements.isEmpty)
    }

    @Test("a 10 MB title is cut to 256 characters and 600 elements to 512", .tags(.negative))
    func caps() throws {
        let long = String(repeating: "x", count: 10_000_000)
        let many = (0..<600).map { item("\($0)", x: Double($0)) }
        let apps: [Int32: FakeApp] = [
            1: FakeApp(items: [item(long)], itemCost: .zero),
            2: FakeApp(items: many, itemCost: .zero),
        ]
        let reply = scan(FakeAccessibility(apps: apps, clock: clock), [1, 2])
        try #require(reply.apps.count == 2)
        #expect(reply.apps[0].elements.first?.title?.count == 256)
        #expect(reply.apps.flatMap(\.elements).count == 512)
        #expect(reply.droppedElements == 89)
    }

    @Test("kAXErrorCannotComplete at once is no Accessibility server; after the timeout it is a hang")
    func cannotComplete() {
        let apps: [Int32: FakeApp] = [
            1: FakeApp(bar: .cannotComplete, barCost: .milliseconds(2)),
            2: FakeApp(bar: .cannotComplete, barCost: .milliseconds(100)),
        ]
        #expect(outcomes(scan(FakeAccessibility(apps: apps, clock: clock), [1, 2])) == [.noExtrasBar, .timedOut])
    }

    @Test("no value, an unsupported attribute and an element that is gone mean no extras bar; other errors fail")
    func errorCodes() {
        let apps: [Int32: FakeApp] = [
            1: FakeApp(bar: .noValue), 2: FakeApp(bar: .attributeUnsupported), 3: FakeApp(bar: .invalidUIElement),
            4: FakeApp(bar: .failure), 5: FakeApp(bar: .illegalArgument),
        ]
        #expect(
            outcomes(scan(FakeAccessibility(apps: apps, clock: clock), [1, 2, 3, 4, 5]))
                == [.noExtrasBar, .noExtrasBar, .noExtrasBar, .failed, .failed])
    }

    @Test("not trusted: no call reaches an app, and every app is not trusted", .tags(.negative))
    func notTrusted() {
        var apps: [Int32: FakeApp] = [:]
        for pid in Int32(1)...9 {
            apps[pid] = FakeApp(items: [item()])
        }
        let accessibility = FakeAccessibility(apps: apps, trust: [false], clock: clock)
        let reply = scan(accessibility, Array(1...9))
        #expect(!reply.trusted)
        #expect(outcomes(reply) == Array(repeating: .notTrusted, count: 9))
        #expect(accessibility.calls == 0)
    }

    @Test("an app answering kAXErrorAPIDisabled while the scanner stays trusted refused it", .tags(.negative))
    func refusedWhileTrusted() {
        let apps: [Int32: FakeApp] = [
            1: FakeApp(items: [item()]), 2: FakeApp(bar: .apiDisabled), 3: FakeApp(items: [item()]),
        ]
        let accessibility = FakeAccessibility(apps: apps, trust: [true, true], clock: clock)
        let reply = scan(accessibility, [1, 2, 3])
        #expect(reply.trusted)
        #expect(outcomes(reply) == [.read, .refused, .read])
        #expect(accessibility.trustReads == 2)
    }

    @Test("Accessibility turned off mid-scan: the scan stops and the rest are not trusted", .tags(.negative))
    func revokedMidScan() {
        let apps: [Int32: FakeApp] = [
            1: FakeApp(items: [item()]), 2: FakeApp(bar: .apiDisabled), 3: FakeApp(items: [item()]),
        ]
        let accessibility = FakeAccessibility(apps: apps, trust: [true, false], clock: clock)
        let reply = scan(accessibility, [1, 2, 3])
        #expect(!reply.trusted)
        #expect(outcomes(reply) == [.read, .notTrusted, .notTrusted])
        #expect(accessibility.calls == 4)
    }

    @Test("an item's identifier, title, description and frame come through as read")
    func attributes() {
        let read = ElementAttributes(
            identifier: "com.lucasvu-labs.nookbar.icon", title: nil, description: "NookBar",
            frame: ElementFrame(x: 2006, y: 3.5, width: 24, height: 24))
        let reply = scan(FakeAccessibility(apps: [9: FakeApp(items: [read])], clock: clock), [9])
        let element = reply.apps.first?.elements.first
        #expect(reply.apps.first?.processIdentifier == 9)
        #expect(element?.identifier == "com.lucasvu-labs.nookbar.icon")
        #expect(element?.title == nil)
        #expect(element?.itemDescription == "NookBar")
        #expect(element?.frame == ElementFrame(x: 2006, y: 3.5, width: 24, height: 24))
    }
}
