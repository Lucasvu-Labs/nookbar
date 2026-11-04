#if DEBUG
    import AppKit
    import CoreGraphics
    import NookBarCore

    /// The synthetic input of `make probes`. Every mouse or scroll event passes `ProbeGuard` against the frames of the
    /// probe's and the helper's own items first, and every event carries `SyntheticEvent.tag` (R3, INV1, INV3).
    enum ProbeEvents {
        enum Failure: Error, CustomStringConvertible {
            case refused(String)
            case unavailable
            case inUse

            var description: String {
                switch self {
                case .refused(let reason): "the target check refused: \(reason)"
                case .unavailable: "macOS made no event"
                case .inUse: "the pointer moved or a button stayed down for 10 s, so someone is using the mouse"
                }
            }
        }

        /// How a drag moves: how long the button stays down before the first move, and the pause after each of its
        /// 20 moves.
        struct Pace {
            let hold: Duration
            let step: Duration

            /// D3: 20 moves in 120 ms, right after the button goes down.
            static let quick = Pace(hold: .zero, step: .milliseconds(6))
            /// Closer to a hand: the button down for 300 ms, then 20 moves in 500 ms.
            static let held = Pace(hold: .milliseconds(300), step: .milliseconds(25))
        }

        private static let source = CGEventSource(stateID: .hidSystemState)

        /// Where the pointer is now, in Quartz coordinates.
        static var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }

        /// The frames of the items that the probe and its helper created, by accessibility identifier, read from
        /// NookBar's own processes only, so that the reading is quick and fresh.
        static func ownFrames() -> [String: CGRect] {
            var frames: [String: CGRect] = [:]
            for reading in ProbeMenuBar.nookBarItems() {
                if let identifier = reading.identifier, let frame = reading.frame { frames[identifier] = frame }
            }
            return frames
        }

        /// Waits until Accessibility lists each of `identifiers` among the own items, for 3 s at most: a new item can
        /// take longer than the usual 700 ms to show there.
        static func waitForOwnItems(_ identifiers: [String]) async {
            try? await Task.sleep(for: .milliseconds(700))
            for _ in 0..<23 {
                let frames = ownFrames()
                if identifiers.allSatisfy({ frames[$0] != nil }) { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }

        /// The own items' frames once two readings 300 ms apart agree within 1 pt for each of `identifiers`, or nil
        /// when they have not after 10 s: the menu bar keeps moving for a while after an item comes or goes.
        static func settledFrames(_ identifiers: [String]) async -> [String: CGRect]? {
            var last = ownFrames()
            for _ in 0..<33 {
                try? await Task.sleep(for: .milliseconds(300))
                let now = ownFrames()
                let settled = identifiers.allSatisfy { identifier in
                    guard let old = last[identifier], let new = now[identifier] else { return false }
                    return abs(old.minX - new.minX) <= 1 && abs(old.minY - new.minY) <= 1
                        && abs(old.width - new.width) <= 1
                }
                if settled { return now }
                last = now
            }
            return nil
        }

        /// Runs `action` with settled frames of the own items read just before it. When the frames do not settle, or
        /// the target check refuses because the menu bar moved in the meantime, it reads them again and tries once
        /// more, three times in all, and then throws the refusal; it returns the action's value and the number of
        /// tries. A refused drag or click has posted no button event.
        static func withSettledFrames<Value>(
            _ identifiers: [String], _ action: ([String: CGRect]) async throws -> Value
        ) async throws -> (value: Value, attempts: Int) {
            var attempt = 0
            while true {
                attempt += 1
                do {
                    guard let frames = await settledFrames(identifiers) else {
                        throw Failure.refused("the menu bar kept moving for 10 s")
                    }
                    return (try await action(frames), attempt)
                } catch Failure.refused where attempt < 3 {
                    try await Task.sleep(for: .seconds(1))
                } catch Failure.refused(let reason) {
                    // R3.b: the result names how many tries were refused.
                    throw Failure.refused("\(reason), after \(attempt) tries")
                }
            }
        }

        /// Waits until the pointer has stood still, with no button down, for half a second, so that a probe never
        /// presses a button while someone moves the mouse (INV1); gives up after 10 s.
        static func waitUntilStill() async throws {
            var last = pointer
            var still = 0
            for _ in 0..<100 {
                try await Task.sleep(for: .milliseconds(100))
                let now = pointer
                let pressed = CGEventSource.buttonState(.hidSystemState, button: .left)
                still = now == last && !pressed ? still + 1 : 0
                last = now
                if still >= 5 { return }
            }
            throw Failure.inUse
        }

        /// The button the probe holds down, where and with which flags, so that a SIGTERM can release it.
        private(set) static var pressed: (point: CGPoint, flags: CGEventFlags)?

        /// Releases the button the probe holds down, if any; the run's SIGTERM handler calls it first.
        static func releasePressed() {
            guard let pressed else { return }
            try? post(.leftMouseUp, at: pressed.point, flags: pressed.flags)
            self.pressed = nil
        }

        /// A drag from `start` to `end` in 20 moves at `pace`, with ⌘ held unless `command` is false. The button
        /// never stays down: a failure once it is down still releases it, and so does a SIGTERM.
        static func drag(from start: CGPoint, to end: CGPoint, command: Bool = true, pace: Pace = .quick) async throws {
            try permit(from: start, to: end)
            let flags: CGEventFlags = command ? .maskCommand : []
            try post(.mouseMoved, at: start, flags: [])
            try await Task.sleep(for: .milliseconds(30))
            try confirm(start, end)
            try post(.leftMouseDown, at: start, flags: flags)
            pressed = (start, flags)
            var point = start
            do {
                if pace.hold > .zero { try await Task.sleep(for: pace.hold) }
                let steps = 20
                for step in 1...steps {
                    let fraction = Double(step) / Double(steps)
                    point = CGPoint(
                        x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
                    try post(.leftMouseDragged, at: point, flags: flags)
                    pressed = (point, flags)
                    try await Task.sleep(for: pace.step)
                }
                try post(.leftMouseUp, at: end, flags: flags)
                pressed = nil
            } catch {
                releasePressed()
                throw error
            }
        }

        static func click(at point: CGPoint) async throws {
            try permit(from: point, to: point)
            try post(.mouseMoved, at: point, flags: [])
            try await Task.sleep(for: .milliseconds(30))
            try confirm(point, point)
            try post(.leftMouseDown, at: point, flags: [])
            pressed = (point, [])
            do {
                try await Task.sleep(for: .milliseconds(40))
                try post(.leftMouseUp, at: point, flags: [])
                pressed = nil
            } catch {
                releasePressed()
                throw error
            }
        }

        /// Right before a button goes down: the pointer is still where the probe put it, no button is down, and the
        /// target check passes again on frames read now, since the menu bar can move during the pause before it.
        private static func confirm(_ start: CGPoint, _ end: CGPoint) throws {
            let now = pointer
            guard abs(now.x - start.x) <= 1, abs(now.y - start.y) <= 1,
                !CGEventSource.buttonState(.hidSystemState, button: .left)
            else { throw Failure.inUse }
            try permit(from: start, to: end)
        }

        static func move(to point: CGPoint) throws {
            try permit(from: point, to: point)
            try post(.mouseMoved, at: point, flags: [])
        }

        static func scroll(at point: CGPoint, lines: Int32) throws {
            try permit(from: point, to: point)
            guard
                let event = CGEvent(
                    scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)
            else { throw Failure.unavailable }
            event.location = point
            event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.tag)
            event.post(tap: .cghidEventTap)
        }

        /// The one move the check lets through: back to where the pointer was before a probe's first drag (R3).
        static func returnPointer(to point: CGPoint) {
            try? post(.mouseMoved, at: point, flags: [])
        }

        /// One key press and release with `flags`, for G8 only, after its hotkey registered (R3).
        static func key(_ code: CGKeyCode, flags: CGEventFlags) throws {
            for down in [true, false] { try postKey(code, down: down, flags: flags) }
        }

        /// One press of `code` inside presses of its modifier keys, each a key event of its own, for G8 only, after its
        /// hotkey registered (R3). The modifiers always go up again, also after a failure.
        static func chord(_ code: CGKeyCode, modifiers: [(key: CGKeyCode, flag: CGEventFlags)]) throws {
            var held: CGEventFlags = []
            var down: [(key: CGKeyCode, flag: CGEventFlags)] = []
            defer {
                for modifier in down.reversed() {
                    held.remove(modifier.flag)
                    try? postKey(modifier.key, down: false, flags: held, modifier: true)
                }
            }
            for modifier in modifiers {
                held.insert(modifier.flag)
                try postKey(modifier.key, down: true, flags: held, modifier: true)
                down.append(modifier)
            }
            try postKey(code, down: true, flags: held)
            try postKey(code, down: false, flags: held)
        }

        /// A key event; a modifier key's is a flagsChanged event, as the keyboard sends it.
        private static func postKey(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, modifier: Bool = false) throws {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else {
                throw Failure.unavailable
            }
            if modifier { event.type = .flagsChanged }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.tag)
            event.post(tap: .cghidEventTap)
        }

        private static func permit(from start: CGPoint, to end: CGPoint) throws {
            let decision = ProbeGuard.check(
                from: start, to: end, ownItems: Array(ownFrames().values), menuBars: ProbeGuard.menuBars)
            if case .refused(let reason) = decision { throw Failure.refused(reason) }
        }

        private static func post(_ type: CGEventType, at point: CGPoint, flags: CGEventFlags) throws {
            guard
                let event = CGEvent(
                    mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            else { throw Failure.unavailable }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.tag)
            event.post(tap: .cghidEventTap)
        }
    }

    /// A listen-only tap on the session's events, mouse events unless told otherwise: how many pass while a probe posts,
    /// and how many of those carry the tag (R3.a). An untagged one in that time came from a hand on the mouse.
    final class ProbeEventTap {
        private(set) var tagged = 0
        private(set) var untagged = 0
        private var port: CFMachPort?
        private var source: CFRunLoopSource?

        /// Nil when macOS refuses the tap, for instance without Input Monitoring.
        init?(types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved, .scrollWheel]) {
            let mask = types.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << CGEventMask($1.rawValue) }
            guard
                let port = CGEvent.tapCreate(
                    tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask,
                    callback: { _, type, event, info in
                        // The two "tap disabled" types are not events; the source runs on the main run loop.
                        if let info, type.rawValue < 32 {
                            let tag = event.getIntegerValueField(.eventSourceUserData)
                            MainActor.assumeIsolated {
                                Unmanaged<ProbeEventTap>.fromOpaque(info).takeUnretainedValue().count(tag)
                            }
                        }
                        return Unmanaged.passUnretained(event)
                    }, userInfo: Unmanaged.passUnretained(self).toOpaque())
            else { return nil }
            self.port = port
            source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
        }

        func reset() {
            tagged = 0
            untagged = 0
        }

        func stop() {
            guard let port else { return }
            CGEvent.tapEnable(tap: port, enable: false)
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            CFMachPortInvalidate(port)
            self.port = nil
            source = nil
        }

        private func count(_ tag: Int64) {
            if tag == SyntheticEvent.tag { tagged += 1 } else { untagged += 1 }
        }
    }

    extension ProbeMenuBar {
        /// The accessibility element of an item that `pid` lists under `identifier`.
        static func element(identifier: String, pid: pid_t) -> AXUIElement? {
            let application = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(application, 0.5)
            guard let bar = element(application, kAXExtrasMenuBarAttribute) else { return nil }
            return elements(bar, kAXChildrenAttribute).first { string($0, kAXIdentifierAttribute) == identifier }
        }

        /// Whether `frame` lies on a display's menu bar, by its midpoint.
        static func isOnMenuBar(_ frame: CGRect?) -> Bool {
            guard let frame, frame.width > 0 else { return false }
            return ProbeGuard.menuBars.contains { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) }
        }
    }
#endif
