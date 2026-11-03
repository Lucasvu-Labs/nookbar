import Foundation
import NookBarCore
import Testing

@Suite("Copy election")
struct CopyElectionTests {
    private let launch = Date(timeIntervalSince1970: 1_800_000_000)

    private func copy(_ processIdentifier: Int32, startedAfter seconds: TimeInterval) -> RunningCopy {
        RunningCopy(processIdentifier: processIdentifier, startTime: launch.addingTimeInterval(seconds))
    }

    @Test("a copy alone keeps running")
    func alone() {
        #expect(CopyElection.decide(this: copy(10, startedAfter: 0), others: []) == .keepRunning)
    }

    @Test("a later copy hands over to the copy that started first")
    func laterCopyHandsOver() {
        let first = copy(30, startedAfter: 0)
        let second = copy(31, startedAfter: 5)
        let outcome = CopyElection.decide(this: copy(20, startedAfter: 9), others: [second, first])
        #expect(outcome == .handOver(to: first))
    }

    @Test("the copy that started first keeps running")
    func firstKeepsRunning() {
        let outcome = CopyElection.decide(this: copy(20, startedAfter: 0), others: [copy(30, startedAfter: 1)])
        #expect(outcome == .keepRunning)
    }

    @Test("on a tie the copy with the lower process ID keeps running")
    func tieGoesToTheLowerProcessIdentifier() {
        let other = copy(5, startedAfter: 0)
        #expect(CopyElection.decide(this: copy(9, startedAfter: 0), others: [other]) == .handOver(to: other))
        #expect(CopyElection.decide(this: copy(3, startedAfter: 0), others: [other]) == .keepRunning)
    }
}
