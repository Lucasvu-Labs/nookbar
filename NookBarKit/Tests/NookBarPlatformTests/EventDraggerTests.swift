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
}
