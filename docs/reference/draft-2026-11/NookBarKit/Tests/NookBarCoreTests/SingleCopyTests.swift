import Foundation
import NookBarCore
import Testing

@Suite("SingleCopy")
struct SingleCopyTests {
    private let launch = Date(timeIntervalSince1970: 1_792_727_000)

    private func copy(_ processID: Int32, startedAfter seconds: TimeInterval) -> RunningCopy {
        RunningCopy(processID: processID, started: launch.addingTimeInterval(seconds))
    }

    @Test("a copy that finds no other copy runs")
    func alone() {
        #expect(SingleCopy.decision(for: copy(500, startedAfter: 0), running: []) == .run)
    }

    @Test("a copy hands over to one that started before it, and that one keeps running")
    func laterCopyHandsOver() {
        let first = copy(900, startedAfter: 0)
        // Process IDs wrap around, so a later copy can have the lower one.
        let second = copy(400, startedAfter: 2)
        #expect(SingleCopy.decision(for: second, running: [first]) == .handOver(to: 900))
        #expect(SingleCopy.decision(for: first, running: [second]) == .run)
    }

    @Test("of several copies, each later one hands over to the copy that started first")
    func earliestOfSeveral() {
        let copies = [copy(700, startedAfter: 1), copy(300, startedAfter: 0), copy(800, startedAfter: 2)]
        for current in copies {
            let expected: LaunchDecision = current.processID == 300 ? .run : .handOver(to: 300)
            #expect(SingleCopy.decision(for: current, running: copies) == expected)
        }
    }

    @Test("of copies that started at the same moment, the lower process ID keeps running")
    func sameStartTime() {
        let lower = copy(600, startedAfter: 0)
        let higher = copy(601, startedAfter: 0)
        #expect(SingleCopy.decision(for: higher, running: [lower]) == .handOver(to: 600))
        #expect(SingleCopy.decision(for: lower, running: [higher]) == .run)
    }

    @Test("this copy listed among the running ones is not another copy")
    func ownEntry() {
        let current = copy(500, startedAfter: 1)
        #expect(SingleCopy.decision(for: current, running: [current]) == .run)
        #expect(SingleCopy.decision(for: current, running: [current, copy(800, startedAfter: 3)]) == .run)
    }
}
