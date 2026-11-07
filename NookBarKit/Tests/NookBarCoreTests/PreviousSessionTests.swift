import Foundation
import NookBarCore
import Testing

@Suite("Previous session")
struct PreviousSessionTests {
    private let started = Date(timeIntervalSince1970: 1_794_046_500.25)

    @Test("no session.lock means the last session ended normally")
    func noMarker() {
        #expect(PreviousSession.judge(found: false, record: nil, startTime: { _ in nil }) == .clean)
    }

    @Test("a lock whose process no longer runs, or that cannot be read, means an abnormal end", .tags(.negative))
    func abnormalEnd() {
        let record = SessionRecord(processIdentifier: 4321, startTime: started)
        #expect(PreviousSession.judge(found: true, record: record, startTime: { _ in nil }) == .endedAbnormally)
        #expect(PreviousSession.judge(found: true, record: nil, startTime: { _ in self.started }) == .endedAbnormally)
    }

    @Test("a lock of a copy that still runs belongs to that copy")
    func liveCopy() {
        let record = SessionRecord(processIdentifier: 4321, startTime: started)
        #expect(
            PreviousSession.judge(found: true, record: record, startTime: { $0 == 4321 ? self.started : nil })
                == .ownedByAnotherCopy)
    }

    @Test("a process ID used again by another process is no live copy", .tags(.negative))
    func reusedProcessIdentifier() {
        let record = SessionRecord(processIdentifier: 4321, startTime: started)
        let later = started.addingTimeInterval(3600)
        #expect(PreviousSession.judge(found: true, record: record, startTime: { _ in later }) == .endedAbnormally)
    }
}
