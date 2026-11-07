import Foundation
import NookBarCore
import NookBarStorage
import Testing

@Suite("Session marker")
struct SessionMarkerTests {
    private let started = Date(timeIntervalSince1970: 1_794_046_500.25)

    private func record(_ processIdentifier: Int32 = 1111) -> SessionRecord {
        SessionRecord(processIdentifier: processIdentifier, startTime: started)
    }

    private func storedRecord(_ folder: borrowing TemporaryFolder) -> SessionRecord? {
        (try? Data(contentsOf: folder.url("session.lock"))).flatMap {
            try? JSONDecoder().decode(SessionRecord.self, from: $0)
        }
    }

    @Test("a clean start writes a 0600 session.lock that quitting removes")
    func cleanStart() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        let marker = SessionMarker(folder: folder.data)
        #expect(try marker.begin(record(), startTime: { _ in nil }) == .clean)
        #expect(storedRecord(folder) == record())
        #expect(mode(folder.url("session.lock")) == 0o600)
        #expect(folder.text("session.lock")?.contains(#""schemaVersion" : 1"#) == true)
        marker.end()
        #expect(folder.names().isEmpty)
    }

    @Test("a lock left by a process that ended is reported and replaced", .tags(.negative))
    func staleLock() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write(#"{"schemaVersion": 1, "processIdentifier": 2222, "startTime": 1}"#, to: "session.lock")
        let marker = SessionMarker(folder: folder.data)
        #expect(try marker.begin(record(), startTime: { _ in nil }) == .endedAbnormally)
        #expect(storedRecord(folder) == record())
    }

    @Test("the draft's plain-text lock counts as an abnormal end and is replaced", .tags(.negative))
    func draftLock() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write("12345\n", to: "session.lock")
        let marker = SessionMarker(folder: folder.data)
        #expect(try marker.begin(record(), startTime: { _ in nil }) == .endedAbnormally)
        #expect(storedRecord(folder) == record())
    }

    @Test("a second copy leaves the lock of a copy that still runs alone", .tags(.negative))
    func liveCopyKeepsItsLock() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        let first = SessionMarker(folder: folder.data)
        _ = try first.begin(record(1111), startTime: { _ in nil })
        let second = SessionMarker(folder: folder.data)
        let live = { (pid: Int32) in pid == 1111 ? self.started : nil }
        #expect(try second.begin(record(2222), startTime: live) == .ownedByAnotherCopy)
        second.end()
        #expect(storedRecord(folder) == record(1111))
        first.end()
        #expect(folder.names().isEmpty)
    }
}
