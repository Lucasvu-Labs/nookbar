import Foundation

/// What a command looked for and did not find (AUTO-01, AUTO-05).
public enum CommandTarget: String, Sendable {
    case item
    case profile
}

/// Why a command did not run (AUTO-01, AUTO-06; R2 and R5 of slice 12), with the reason it carries: case names for the
/// log and the AppleScript error number a script ends with. It never holds the name the caller gave.
public enum CommandFailure: Equatable, Sendable {
    /// Clicking an item, listing the items and switching profiles need Accessibility.
    case needsAccessibility
    /// No item or profile matches the name, or several do (AUTO-05).
    case notFound(CommandTarget)
    /// A delegated click was refused or failed (ADR-FURL-2026-11-09-001).
    case clickRefused(ClickReason)
    /// A profile switch was refused (PROF-09).
    case switchRefused(ArrangeReason)
    /// The command came before NookBar was ready, beyond the commands it holds (R5.d).
    case notReady

    /// `errAENoSuchObject` (-1728) when nothing matches, `errAEEventFailed` (-10000) otherwise (Q1).
    public var scriptErrorNumber: Int {
        switch self {
        case .notFound: -1728
        case .needsAccessibility, .clickRefused, .switchRefused, .notReady: -10000
        }
    }

    /// The failure in the log: case names only.
    public var logName: String {
        switch self {
        case .needsAccessibility: "needs-accessibility"
        case .notFound(let target): "no-such-\(target.rawValue)"
        case .clickRefused(let reason): "click-refused \(reason.logName)"
        case .switchRefused(let reason): "switch-refused \(reason.name)"
        case .notReady: "not-ready"
        }
    }
}

/// How a command ended (AUTO-06).
public enum CommandResult: Equatable, Sendable {
    case done
    /// `list items`'s answer: the names, left to right.
    case items([String])
    case failed(CommandFailure)

    public var logName: String {
        switch self {
        case .done: "done"
        case .items(let names): "\(names.count) items"
        case .failed(let failure): failure.logName
        }
    }
}

/// What the command router tells the log: kind, source and result only, never a name or a link (AUTO-06, DIAG-03).
public enum CommandEvent: Equatable, Sendable {
    case ran(Command.Kind, from: CommandSource, result: CommandResult)
    /// A link NookBar does not handle.
    case ignored(from: CommandSource)
    /// A command that came before NookBar was ready, kept until it is.
    case held(Command.Kind, from: CommandSource)
    /// A command that came before NookBar was ready when the queue was full (R5.d).
    case dropped(Command.Kind, from: CommandSource)

    public var logLine: String {
        switch self {
        case .ran(let kind, let source, let result):
            "Command \(kind.rawValue) from \(source.rawValue): \(result.logName)"
        case .ignored(let source):
            "Command ignored from \(source.rawValue): not a link NookBar handles"
        case .held(let kind, let source):
            "Command \(kind.rawValue) from \(source.rawValue): held until NookBar is ready"
        case .dropped(let kind, let source):
            "Command \(kind.rawValue) from \(source.rawValue): dropped, NookBar is not ready"
        }
    }
}

/// The commands that come before NookBar is ready, in order, at most `room` of them (R5 of slice 12).
public struct CommandQueue<Element> {
    public static var room: Int { 16 }

    public private(set) var waiting: [Element] = []

    public init() {}

    /// Keeps `element` for later; false, keeping nothing, when `room` commands already wait.
    public mutating func hold(_ element: Element) -> Bool {
        guard waiting.count < Self.room else { return false }
        waiting.append(element)
        return true
    }

    /// The commands kept, in order; the queue is empty after.
    public mutating func drain() -> [Element] {
        defer { waiting = [] }
        return waiting
    }
}
