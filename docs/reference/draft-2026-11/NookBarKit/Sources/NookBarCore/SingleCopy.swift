import Foundation

/// A copy of the app whose process runs, and when that process started.
public struct RunningCopy: Equatable, Sendable {
    public let processID: Int32
    public let started: Date

    public init(processID: Int32, started: Date) {
        self.processID = processID
        self.started = started
    }
}

/// What a copy of the app does once it has started.
public enum LaunchDecision: Equatable, Sendable {
    case run
    /// Bring the copy with this process ID forward, then quit.
    case handOver(to: Int32)
}

/// One copy of Furl runs at a time, the one that started first (ADR-WS-2026-10-23-001).
public enum SingleCopy {
    /// What `current` does when `running` are the copies with Furl's bundle identifier whose processes are alive.
    /// Comparing start times, rather than handing over to any other copy, keeps two copies that start together from
    /// both quitting; at the same start time the lower process ID keeps running.
    public static func decision(for current: RunningCopy, running: [RunningCopy]) -> LaunchDecision {
        let first = running.filter { $0.processID != current.processID }.min(by: startsBefore)
        guard let first, startsBefore(first, current) else { return .run }
        return .handOver(to: first.processID)
    }

    private static func startsBefore(_ one: RunningCopy, _ other: RunningCopy) -> Bool {
        (one.started, one.processID) < (other.started, other.processID)
    }
}
