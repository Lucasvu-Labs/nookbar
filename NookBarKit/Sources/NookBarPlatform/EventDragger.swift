import CoreGraphics
import NookBarCore
import Synchronization
import os

/// NookBar's ⌘-drags of other apps' status items (HIDE-01, HIDE-25, HIDE-29, ADR-FURL-2026-11-08-003): the one file of
/// the shipped code that creates and posts events (`ScanBoundaryTests`). Every event is a left mouse event tagged with
/// `SyntheticEvent.tag`. It posts nothing unless macOS lets NookBar post events (`CGPreflightPostEventAccess`, a check
/// that never prompts), and it never leaves the button down on purpose: a Space change, an error or quit releases a
/// drag under way at its start point, with ⌘, and puts the pointer back (`releaseHeld()`), once.
public final class EventDragger: ItemDragging, ItemClicking {
    /// How many dragged events `.quick` and `.held` drags post between the button going down and up (`16` for `.snappy`).
    public static let moves = 20

    private struct PaceTiming {
        let settle: Duration
        let hold: Duration?
        let moves: Int
        let step: Duration
        let endHold: Duration?
        let afterUp: Duration?
    }

    // ADR-FURL-2026-11-21-001: .snappy holds 180 ms at start + 80 ms at target + 25 ms post-release settle; .held fallback adds 100 ms + 30 ms.
    private static func timing(for pace: DragPace) -> PaceTiming {
        switch pace {
        case .quick:
            PaceTiming(
                settle: .milliseconds(30), hold: nil, moves: moves, step: .milliseconds(6),
                endHold: nil, afterUp: nil)
        case .snappy:
            PaceTiming(
                settle: .milliseconds(25), hold: .milliseconds(180), moves: 16, step: .milliseconds(10),
                endHold: .milliseconds(80), afterUp: .milliseconds(25))
        case .held:
            PaceTiming(
                settle: .milliseconds(30), hold: .milliseconds(300), moves: moves, step: .milliseconds(25),
                endHold: .milliseconds(100), afterUp: .milliseconds(30))
        }
    }

    /// One event as the dragger makes it.
    public enum Kind: Sendable {
        case moved
        case down
        case dragged
        case up
    }

    /// What the dragger needs of macOS; tests replace each call, so that no test posts an event.
    public struct System: Sendable {
        public var mayPost: @Sendable () -> Bool
        /// Posts an event the dragger made and tagged.
        public var send: @Sendable (CGEvent) -> Void
        /// Where the pointer is, in the coordinates of events.
        public var pointer: @Sendable () -> ScreenPoint
        public var buttonDown: @Sendable () -> Bool
        public var sleep: @Sendable (Duration) async throws -> Void

        public init(
            mayPost: @escaping @Sendable () -> Bool, send: @escaping @Sendable (CGEvent) -> Void,
            pointer: @escaping @Sendable () -> ScreenPoint, buttonDown: @escaping @Sendable () -> Bool,
            sleep: @escaping @Sendable (Duration) async throws -> Void
        ) {
            self.mayPost = mayPost
            self.send = send
            self.pointer = pointer
            self.buttonDown = buttonDown
            self.sleep = sleep
        }

        /// macOS itself: events go in at the HID level, as a mouse's would, and the drag sleeps between them.
        public static let macOS = System(
            mayPost: { CGPreflightPostEventAccess() },
            send: { $0.post(tap: .cghidEventTap) },
            pointer: {
                let location = CGEvent(source: nil)?.location ?? .zero
                return ScreenPoint(x: Double(location.x), y: Double(location.y))
            },
            buttonDown: { CGEventSource.buttonState(.combinedSessionState, button: .left) },
            sleep: { try await Task.sleep(for: $0) })
    }

    /// A drag with its button down: where it started, and where the pointer was before it.
    private struct Held {
        var start: ScreenPoint
        var origin: ScreenPoint
    }

    private struct State {
        /// A drag is under way, from its first event to its last.
        var active = false
        var held: Held?
        /// Set when `releaseHeld()` released the drag under way, so that the drag posts nothing more.
        var released = false
    }

    private let system: System
    private let state = Mutex(State())

    public init(system: System = .macOS) {
        self.system = system
    }

    public var canPost: Bool {
        system.mayPost()
    }

    /// A left mouse event of `kind` at `point`, with ⌘ when `command`, tagged with `SyntheticEvent.tag`; nil when macOS
    /// makes none.
    public static func event(_ kind: Kind, at point: ScreenPoint, command: Bool) -> CGEvent? {
        let type: CGEventType =
            switch kind {
            case .moved: .mouseMoved
            case .down: .leftMouseDown
            case .dragged: .leftMouseDragged
            case .up: .leftMouseUp
            }
        guard
            let event = CGEvent(
                mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                mouseCursorPosition: CGPoint(x: point.x, y: point.y), mouseButton: .left)
        else { return nil }
        event.flags = command ? .maskCommand : []
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.tag)
        return event
    }

    /// The log line of the check before the press when it refuses a drag (R3 of SPEC-FURL-2026-11-13-003): how far the
    /// pointer was from the start, the larger axis rounded up to whole points, and whether the left button was down,
    /// so that an owner check can tell a hand on the mouse from a move that missed the start. Numbers and yes or no only.
    public static func checkLine(pointer: ScreenPoint, start: ScreenPoint, buttonDown: Bool) -> String {
        let distance = Int(max(abs(pointer.x - start.x), abs(pointer.y - start.y)).rounded(.up))
        return "The check before the press refused the drag: the pointer was \(distance) pt from the start, "
            + "button down: \(buttonDown ? "yes" : "no")"
    }

    public func drag(from start: ScreenPoint, to end: ScreenPoint, pace: DragPace) async throws {
        guard canPost else { throw DragError.unavailable }
        // A cancelled task, as when NookBar quits, posts nothing at all.
        guard !Task.isCancelled else { throw DragError.interrupted }
        let timing = Self.timing(for: pace)
        let origin = system.pointer()
        state.withLock { $0 = State(active: true) }
        defer { state.withLock { $0.active = false } }
        try post(.moved, at: start, command: false)
        do {
            try await system.sleep(timing.settle)
        } catch {
            // A cancelled task, as when NookBar quits: nothing is pressed yet, and the pointer goes back.
            try? post(.moved, at: origin, command: false)
            throw DragError.interrupted
        }
        // Right before the button goes down: the pointer is still where NookBar put it and no button is down, or
        // someone is using the mouse (S0's probes did the same).
        let now = system.pointer()
        let buttonDown = system.buttonDown()
        guard abs(now.x - start.x) <= 1, abs(now.y - start.y) <= 1, !buttonDown else {
            let checkLine = Self.checkLine(pointer: now, start: start, buttonDown: buttonDown)
            NookBarLog.layout.notice("\(checkLine, privacy: .public)")
            try? post(.moved, at: origin, command: false)
            throw DragError.mouseInUse
        }
        do {
            try state.withLock { state in
                // A Space change or quit before the button went down: nothing is pressed (R6).
                guard !state.released else { throw DragError.interrupted }
                try post(.down, at: start, command: true)
                state.held = Held(start: start, origin: origin)
            }
        } catch {
            try? post(.moved, at: origin, command: false)
            throw DragError.interrupted
        }
        do {
            if let hold = timing.hold {
                try await system.sleep(hold)
            }
            for index in 1...timing.moves {
                let share = Double(index) / Double(timing.moves)
                let point = ScreenPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
                try state.withLock { state in
                    guard state.held != nil, !state.released else { throw DragError.interrupted }
                    try post(.dragged, at: point, command: true)
                }
                try await system.sleep(timing.step)
            }
            if let endHold = timing.endHold {
                try await system.sleep(endHold)
            }
            try state.withLock { state in
                guard state.held != nil, !state.released else { throw DragError.interrupted }
                try post(.up, at: end, command: true)
                state.held = nil
            }
        } catch {
            // An error, a cancelled task or `releaseHeld()` from a Space change or quit: the button never stays down.
            releaseHeld()
            throw DragError.interrupted
        }
        if let afterUp = timing.afterUp {
            try? await system.sleep(afterUp)
        }
        try? post(.moved, at: origin, command: false)
        NookBarLog.layout.notice("Posted a drag of \(timing.moves) moves")
    }

    /// A button event of a delegated click.
    public enum ClickKind: Sendable {
        case down
        case up
    }

    /// A mouse `button` event of `kind` at `point` for a delegated click, tagged with `SyntheticEvent.tag` and with no
    /// modifier key, whatever keys the user holds (R3.d); nil when macOS makes none.
    public static func clickEvent(_ kind: ClickKind, button: ClickButton, at point: ScreenPoint) -> CGEvent? {
        let type: CGEventType =
            switch (kind, button) {
            case (.down, .left): .leftMouseDown
            case (.up, .left): .leftMouseUp
            case (.down, .right): .rightMouseDown
            case (.up, .right): .rightMouseUp
            }
        guard
            let event = CGEvent(
                mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                mouseCursorPosition: CGPoint(x: point.x, y: point.y), mouseButton: button == .left ? .left : .right)
        else { return nil }
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.tag)
        return event
    }

    /// A delegated click (BAR-03, R3, ADR-FURL-2026-11-19-002): a move to `point`, 30 ms, a check that the pointer is
    /// still there and no button is down, the button down and, 30 ms later, up, with no modifier key, then a move back to
    /// where the pointer was. Once the button is down, its release is always posted, so a click never leaves it down.
    public func click(at point: ScreenPoint, button: ClickButton) async throws {
        guard canPost else { throw DragError.unavailable }
        // A cancelled task, as when NookBar quits, posts nothing at all.
        guard !Task.isCancelled else { throw DragError.interrupted }
        // A drag under way owns the pointer and the button.
        guard !state.withLock({ $0.active }) else { throw DragError.mouseInUse }
        let origin = system.pointer()
        try post(.moved, at: point, command: false)
        do {
            try await system.sleep(.milliseconds(30))
        } catch {
            try? post(.moved, at: origin, command: false)
            throw DragError.interrupted
        }
        let now = system.pointer()
        guard abs(now.x - point.x) <= 1, abs(now.y - point.y) <= 1, !system.buttonDown() else {
            try? post(.moved, at: origin, command: false)
            throw DragError.mouseInUse
        }
        guard let down = Self.clickEvent(.down, button: button, at: point),
            let up = Self.clickEvent(.up, button: button, at: point)
        else {
            try? post(.moved, at: origin, command: false)
            throw DragError.unavailable
        }
        system.send(down)
        // The release follows whatever happens meanwhile: a cancelled sleep only shortens the press.
        try? await system.sleep(.milliseconds(30))
        system.send(up)
        try? post(.moved, at: origin, command: false)
        NookBarLog.bar.notice("Posted a delegated \(button.rawValue, privacy: .public) click")
    }

    public func releaseHeld() {
        state.withLock { state in
            guard let held = state.held else {
                // A drag whose button is not down yet stops before pressing it.
                if state.active {
                    state.released = true
                }
                return
            }
            state.held = nil
            state.released = true
            try? post(.dragged, at: held.start, command: true)
            try? post(.up, at: held.start, command: true)
            try? post(.moved, at: held.origin, command: false)
        }
    }

    private func post(_ kind: Kind, at point: ScreenPoint, command: Bool) throws {
        guard let event = Self.event(kind, at: point, command: command) else { throw DragError.unavailable }
        system.send(event)
    }
}
