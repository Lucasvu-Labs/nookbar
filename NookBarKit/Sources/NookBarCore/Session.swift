import Foundation

/// What `session.lock` holds while NookBar runs: the process and when it started, so that a later launch can tell a
/// copy that still runs from one that ended without removing it (DATA-06).
public struct SessionRecord: Equatable, Sendable, Codable {
    public static let schemaVersion = 1

    public var processIdentifier: Int32
    /// Seconds since 1970, as the kernel's process table gives them.
    public var startTime: Double

    public init(processIdentifier: Int32, startTime: Date) {
        self.processIdentifier = processIdentifier
        self.startTime = startTime.timeIntervalSince1970
    }
}

/// How the session before this launch ended (DATA-06, HIDE-17).
public enum PreviousSession: String, Sendable {
    /// No `session.lock`: it ended normally, or NookBar never ran with this folder.
    case clean
    /// A `session.lock` of a process that no longer runs, or one that cannot be read, such as the draft's plain text.
    case endedAbnormally
    /// A `session.lock` of a copy that still runs, as a Debug build's second copy finds it.
    case ownedByAnotherCopy

    /// Judges the `session.lock` found at launch. `record` is nil when the file is missing or cannot be read;
    /// `startTime(of:)` gives when a live process started, nil once it has ended.
    public static func judge(
        found: Bool,
        record: SessionRecord?,
        startTime: (Int32) -> Date?
    ) -> PreviousSession {
        guard found else { return .clean }
        guard let record, let started = startTime(record.processIdentifier) else { return .endedAbnormally }
        // The same process ID with another start time is another process that got the ID later.
        return abs(started.timeIntervalSince1970 - record.startTime) < 0.001 ? .ownedByAnotherCopy : .endedAbnormally
    }
}
