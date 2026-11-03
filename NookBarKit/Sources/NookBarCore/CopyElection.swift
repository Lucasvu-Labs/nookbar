import Foundation

/// A running copy of NookBar as the single-copy check sees it (ADR-WS-2026-10-23-001).
public struct RunningCopy: Equatable, Sendable {
    public let processIdentifier: Int32
    /// When the process started, from the kernel's process table.
    public let startTime: Date

    public init(processIdentifier: Int32, startTime: Date) {
        self.processIdentifier = processIdentifier
        self.startTime = startTime
    }
}

/// Decides which copy keeps running when several copies of NookBar start (ADR-WS-2026-10-23-001).
public enum CopyElection {
    public enum Outcome: Equatable, Sendable {
        /// No earlier copy runs: this copy goes on starting.
        case keepRunning
        /// An earlier copy runs: this copy brings it forward and exits.
        case handOver(to: RunningCopy)
    }

    /// The copy that started first keeps running, the one with the lower process ID on a tie, so that two copies
    /// started together never both quit.
    public static func decide(this: RunningCopy, others: [RunningCopy]) -> Outcome {
        guard let first = others.filter({ startedBefore($0, this) }).min(by: startedBefore) else { return .keepRunning }
        return .handOver(to: first)
    }

    /// Whether `one` started before `other`, the lower process ID first when they started at the same moment.
    private static func startedBefore(_ one: RunningCopy, _ other: RunningCopy) -> Bool {
        if one.startTime == other.startTime {
            return one.processIdentifier < other.processIdentifier
        }
        return one.startTime < other.startTime
    }
}
