import CoreGraphics
import Foundation
import NookBarCore
import NookBarPlatform
import Synchronization
import Testing

/// The events of a ⌘-drag, read from the dragger instead of posted (HIDE-25, HIDE-29, HIDE-34, R6, R7). No test posts
/// an event.
@Suite("Event dragger")
struct EventDraggerTests {
    /// What one posted event was.
    struct Posted: Equatable {
        var type: CGEventType
        var point: ScreenPoint
        var command: Bool
        var tag: Int64
    }

    /// A pretend macOS: it keeps every event the dragger posts, moves the pointer as a posted event would, and can run
    /// `onSleep` at a given sleep, as a Space change in the middle of a drag would.
    final class Fake: @unchecked Sendable {
        let posted = Mutex<[Posted]>([])
        let pointer = Mutex(ScreenPoint(x: 500, y: 700))
        let sleeps = Mutex(0)
        var mayPost = true
        var buttonDown = false
        /// Moves the pointer once after the first sleep, as a hand on the mouse would.
        var handMoves = false
        var onSleep: [Int: () -> Void] = [:]

        var system: EventDragger.System {
            EventDragger.System(
                mayPost: { self.mayPost },
                send: { event in
                    let point = ScreenPoint(x: Double(event.location.x), y: Double(event.location.y))
                    self.posted.withLock {
                        $0.append(
                            Posted(
                                type: event.type, point: point, command: event.flags.contains(.maskCommand),
                                tag: event.getIntegerValueField(.eventSourceUserData)))
                    }
                    self.pointer.withLock { $0 = point }
                },
                pointer: { self.pointer.withLock { $0 } },
                buttonDown: { self.buttonDown },
                sleep: { _ in
                    let count = self.sleeps.withLock { value -> Int in
                        value += 1
                        return value
                    }
                    if self.handMoves, count == 1 {
                        self.pointer.withLock { $0 = ScreenPoint(x: 10, y: 10) }
                    }
                    self.onSleep[count]?()
                    // As `Task.sleep` does, a cancelled task's sleep throws.
                    try Task.checkCancellation()
                })
        }

        var events: [Posted] { posted.withLock { $0 } }
    }

    private let start = ScreenPoint(x: 1812, y: 15)
    private let end = ScreenPoint(x: 1888, y: 15)

    @Test("a drag posts, all tagged: a move to the item, ⌘ down, 20 drags, ⌘ up at the end, a move back (R7.a)")
    func events() async throws {
        let fake = Fake()
        let dragger = EventDragger(system: fake.system)
        try await dragger.drag(from: start, to: end, pace: .quick)
        let events = fake.events
        try #require(events.count == 24)
        #expect(events.allSatisfy { $0.tag == SyntheticEvent.tag })
        #expect(events.first == Posted(type: .mouseMoved, point: start, command: false, tag: SyntheticEvent.tag))
        #expect(events[1] == Posted(type: .leftMouseDown, point: start, command: true, tag: SyntheticEvent.tag))
        #expect(events[2..<22].allSatisfy { $0.type == .leftMouseDragged && $0.command })
        #expect(events[21].point == end)
        #expect(events[22] == Posted(type: .leftMouseUp, point: end, command: true, tag: SyntheticEvent.tag))
        #expect(
            events[23]
                == Posted(
                    type: .mouseMoved, point: ScreenPoint(x: 500, y: 700), command: false, tag: SyntheticEvent.tag))
        #expect(fake.sleeps.withLock { $0 } == 21)
    }

    @Test("a held drag waits 300 ms with the button down before it moves")
    func heldPace() async throws {
        let fake = Fake()
        try await EventDragger(system: fake.system).drag(from: start, to: end, pace: .held)
        #expect(fake.events.count == 24)
        #expect(fake.sleeps.withLock { $0 } == 22)
    }

    @Test(
        "a Space change at drag 7 of 20 drags back and releases at the start with ⌘, then puts the pointer back (R6.a)")
    func interrupted() async {
        let fake = Fake()
        let dragger = EventDragger(system: fake.system)
        // Sleep 1 follows the move to the item; sleep 8 follows the seventh drag.
        fake.onSleep[8] = { dragger.releaseHeld() }
        await #expect(throws: DragError.interrupted) { try await dragger.drag(from: start, to: end, pace: .quick) }
        let events = fake.events
        let buttons = events.filter { $0.type != .mouseMoved }
        #expect(buttons.filter { $0.type == .leftMouseDragged }.count == 8)
        #expect(buttons.last == Posted(type: .leftMouseUp, point: start, command: true, tag: SyntheticEvent.tag))
        #expect(
            events.last
                == Posted(
                    type: .mouseMoved, point: ScreenPoint(x: 500, y: 700), command: false, tag: SyntheticEvent.tag))
        #expect(events.filter { $0.type == .leftMouseUp }.count == 1)
    }

    @Test("quitting twice in a drag releases the button once (R6.b)")
    func releaseOnce() async {
        let fake = Fake()
        let dragger = EventDragger(system: fake.system)
        fake.onSleep[5] = {
            dragger.releaseHeld()
            dragger.releaseHeld()
        }
        await #expect(throws: DragError.interrupted) { try await dragger.drag(from: start, to: end, pace: .quick) }
        #expect(fake.events.filter { $0.type == .leftMouseUp }.count == 1)
    }

    @Test("with no drag held, releasing posts nothing (R6.c)", .tags(.negative))
    func nothingHeld() async throws {
        let fake = Fake()
        let dragger = EventDragger(system: fake.system)
        dragger.releaseHeld()
        #expect(fake.events.isEmpty)
        try await dragger.drag(from: start, to: end, pace: .quick)
        let count = fake.events.count
        dragger.releaseHeld()
        #expect(fake.events.count == count)
    }

    @Test("a hand on the mouse before the button goes down stops the drag with nothing pressed", .tags(.negative))
    func mouseInUse() async {
        let fake = Fake()
        fake.handMoves = true
        await #expect(throws: DragError.mouseInUse) {
            try await EventDragger(system: fake.system).drag(from: start, to: end, pace: .quick)
        }
        #expect(!fake.events.contains { $0.type == .leftMouseDown })
        let pressed = Fake()
        pressed.buttonDown = true
        await #expect(throws: DragError.mouseInUse) {
            try await EventDragger(system: pressed.system).drag(from: start, to: end, pace: .quick)
        }
        #expect(!pressed.events.contains { $0.type == .leftMouseDown })
    }

    @Test(
        "the check before the press says how far the pointer was, rounded up to whole points, and whether the button was down (R3.a, R3.b of SPEC-FURL-2026-11-13-003)"
    )
    func checkLine() {
        #expect(
            EventDragger.checkLine(pointer: ScreenPoint(x: 1814.4, y: 15), start: start, buttonDown: false)
                == "The check before the press refused the drag: the pointer was 3 pt from the start, button down: no")
        #expect(
            EventDragger.checkLine(pointer: start, start: start, buttonDown: true)
                == "The check before the press refused the drag: the pointer was 0 pt from the start, button down: yes")
        #expect(
            EventDragger.checkLine(pointer: ScreenPoint(x: 1811, y: 9), start: start, buttonDown: false)
                == "The check before the press refused the drag: the pointer was 6 pt from the start, button down: no")
    }

    @Test("a drag cancelled before the button goes down presses nothing and puts the pointer back", .tags(.negative))
    func cancelledBeforeDown() async {
        let fake = Fake()
        fake.onSleep[1] = { withUnsafeCurrentTask { $0?.cancel() } }
        let dragger = EventDragger(system: fake.system)
        let task = Task { try await dragger.drag(from: start, to: end, pace: .quick) }
        await #expect(throws: DragError.interrupted) { try await task.value }
        #expect(!fake.events.contains { $0.type == .leftMouseDown })
        #expect(fake.events.last?.point == ScreenPoint(x: 500, y: 700))
    }

    @Test("a Space change before the button goes down presses nothing and puts the pointer back (R6)", .tags(.negative))
    func releasedBeforeDown() async {
        let fake = Fake()
        let dragger = EventDragger(system: fake.system)
        fake.onSleep[1] = { dragger.releaseHeld() }
        await #expect(throws: DragError.interrupted) { try await dragger.drag(from: start, to: end, pace: .quick) }
        #expect(!fake.events.contains { $0.type == .leftMouseDown })
        #expect(fake.events.last?.point == ScreenPoint(x: 500, y: 700))
    }

    @Test("a drag asked for in a cancelled task posts nothing (HIDE-34)", .tags(.negative))
    func cancelledBeforeStart() async {
        let fake = Fake()
        let dragger = EventDragger(system: fake.system)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await dragger.drag(from: start, to: end, pace: .quick)
        }
        await #expect(throws: DragError.interrupted) { try await task.value }
        #expect(fake.events.isEmpty)
    }

    @Test("without macOS's leave to post events, nothing is posted", .tags(.negative))
    func noLeave() async {
        let fake = Fake()
        fake.mayPost = false
        let dragger = EventDragger(system: fake.system)
        #expect(!dragger.canPost)
        await #expect(throws: DragError.unavailable) { try await dragger.drag(from: start, to: end, pace: .quick) }
        #expect(fake.events.isEmpty)
    }

    @Test("an event the dragger makes is a left mouse event at its point, with ⌘ when asked, and tagged")
    func madeEvent() throws {
        let event = try #require(EventDragger.event(.down, at: start, command: true))
        #expect(event.type == .leftMouseDown)
        #expect(event.location == CGPoint(x: 1812, y: 15))
        #expect(event.flags.contains(.maskCommand))
        #expect(event.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.tag)
        let moved = try #require(EventDragger.event(.moved, at: start, command: false))
        #expect(!moved.flags.contains(.maskCommand))
        #expect(moved.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.tag)
    }

    // MARK: - Delegated clicks (R3)

    /// The modifier keys an event carries; the other bits AppKit sets on every event are left out.
    private static func modifiers(of event: CGEvent) -> CGEventFlags {
        event.flags.intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl, .maskSecondaryFn])
    }

    /// A pretend macOS for clicks: it keeps each event's type, place, modifier keys and tag.
    final class ClickFake: @unchecked Sendable {
        struct Event: Equatable {
            var type: CGEventType
            var point: ScreenPoint
            var modifiers: UInt64
            var tag: Int64
        }

        let posted = Mutex<[Event]>([])
        let pointer = Mutex(ScreenPoint(x: 500, y: 700))
        var mayPost = true
        var buttonDown = false
        var handMoves = false
        let sleeps = Mutex(0)

        var system: EventDragger.System {
            EventDragger.System(
                mayPost: { self.mayPost },
                send: { event in
                    let point = ScreenPoint(x: Double(event.location.x), y: Double(event.location.y))
                    self.posted.withLock {
                        $0.append(
                            Event(
                                type: event.type, point: point,
                                modifiers: EventDraggerTests.modifiers(of: event).rawValue,
                                tag: event.getIntegerValueField(.eventSourceUserData)))
                    }
                    self.pointer.withLock { $0 = point }
                },
                pointer: { self.pointer.withLock { $0 } },
                buttonDown: { self.buttonDown },
                sleep: { _ in
                    let count = self.sleeps.withLock { value -> Int in
                        value += 1
                        return value
                    }
                    if self.handMoves, count == 1 {
                        self.pointer.withLock { $0 = ScreenPoint(x: 10, y: 10) }
                    }
                    try Task.checkCancellation()
                })
        }

        var events: [Event] { posted.withLock { $0 } }
    }

    private let item = ScreenPoint(x: 1512, y: 15)

    @Test("a left click posts, all tagged and with no modifier key: a move to the item, down, up, a move back (R3.a)")
    func leftClick() async throws {
        let fake = ClickFake()
        try await EventDragger(system: fake.system).click(at: item, button: .left)
        let tag = SyntheticEvent.tag
        #expect(
            fake.events == [
                ClickFake.Event(type: .mouseMoved, point: item, modifiers: 0, tag: tag),
                ClickFake.Event(type: .leftMouseDown, point: item, modifiers: 0, tag: tag),
                ClickFake.Event(type: .leftMouseUp, point: item, modifiers: 0, tag: tag),
                ClickFake.Event(type: .mouseMoved, point: ScreenPoint(x: 500, y: 700), modifiers: 0, tag: tag),
            ])
    }

    @Test("a right click posts a right button down and up (R3.e)")
    func rightClick() async throws {
        let fake = ClickFake()
        try await EventDragger(system: fake.system).click(at: item, button: .right)
        #expect(fake.events.map(\.type) == [.mouseMoved, .rightMouseDown, .rightMouseUp, .mouseMoved])
    }

    @Test("a click's events carry no modifier key, ⌘ held or not (R3.d)", .tags(.negative))
    func noModifiers() throws {
        for button in ClickButton.allCases {
            for kind in [EventDragger.ClickKind.down, .up] {
                let event = try #require(EventDragger.clickEvent(kind, button: button, at: item))
                #expect(Self.modifiers(of: event).isEmpty)
                #expect(event.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.tag)
            }
        }
    }

    @Test("without leave to post, a click posts nothing", .tags(.negative))
    func clickCannotPost() async {
        let fake = ClickFake()
        fake.mayPost = false
        await #expect(throws: DragError.unavailable) {
            try await EventDragger(system: fake.system).click(at: item, button: .left)
        }
        #expect(fake.events.isEmpty)
    }

    @Test("a hand on the mouse, or a button down, presses nothing and puts the pointer back", .tags(.negative))
    func clickMouseInUse() async {
        let moved = ClickFake()
        moved.handMoves = true
        await #expect(throws: DragError.mouseInUse) {
            try await EventDragger(system: moved.system).click(at: item, button: .left)
        }
        #expect(moved.events.map(\.type) == [.mouseMoved, .mouseMoved])
        #expect(moved.events.last?.point == ScreenPoint(x: 500, y: 700))
        let pressed = ClickFake()
        pressed.buttonDown = true
        await #expect(throws: DragError.mouseInUse) {
            try await EventDragger(system: pressed.system).click(at: item, button: .left)
        }
        #expect(!pressed.events.contains { [.leftMouseDown, .rightMouseDown].contains($0.type) })
    }

    @Test("a click in a cancelled task, as when NookBar quits, posts nothing", .tags(.negative))
    func clickCancelled() async {
        let fake = ClickFake()
        let dragger = EventDragger(system: fake.system)
        let task = Task {
            try await dragger.click(at: item, button: .left)
        }
        task.cancel()
        _ = await task.result
        #expect(!fake.events.contains { [.leftMouseDown, .leftMouseUp].contains($0.type) })
    }

    @Test("a click while a drag is under way presses nothing and leaves the drag whole (review F3)", .tags(.negative))
    func clickDuringDrag() async throws {
        let fake = Fake()
        let (gate, opener) = AsyncStream<Void>.makeStream()
        let (started, starter) = AsyncStream<Void>.makeStream()
        var system = fake.system
        let base = system.sleep
        let sleeps = Mutex(0)
        // The drag's first sleep waits until the click has been tried; every later sleep, a click's included, does not.
        system.sleep = { duration in
            if sleeps.withLock({ count -> Int in
                count += 1
                return count
            }) == 1 {
                starter.yield()
                for await _ in gate { break }
            }
            try await base(duration)
        }
        let dragger = EventDragger(system: system)
        let drag = Task { try await dragger.drag(from: start, to: end, pace: .quick) }
        for await _ in started { break }
        await #expect(throws: DragError.mouseInUse) {
            try await dragger.click(at: item, button: .left)
        }
        opener.finish()
        try await drag.value
        #expect(fake.events.count == 24)
        #expect(!fake.events.contains { $0.point == item })
    }
}
