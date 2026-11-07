import Foundation
import NookBarCore
import Testing

@Suite("Permission states")
struct PermissionStateTests {
    @Test("not asked and not granted is not determined, asked is denied, granted is granted")
    func states() {
        #expect(PermissionState.of(granted: false, record: PermissionRecord()) == .notDetermined)
        #expect(PermissionState.of(granted: false, record: PermissionRecord(asked: true)) == .denied)
        #expect(PermissionState.of(granted: true, record: PermissionRecord()) == .granted)
        #expect(PermissionState.of(granted: true, record: PermissionRecord(asked: true, seenGranted: true)) == .granted)
    }

    @Test("a permission seen granted earlier and not granted now is revoked, not not determined", .tags(.negative))
    func revoked() {
        #expect(PermissionState.of(granted: false, record: PermissionRecord(seenGranted: true)) == .revoked)
        #expect(
            PermissionState.of(granted: false, record: PermissionRecord(asked: true, seenGranted: true)) == .revoked)
    }

    @Test("the history reads and writes each permission by its own key")
    func historyKeys() throws {
        var history = PermissionHistory()
        history[.accessibility].asked = true
        history[.screenRecording].seenGranted = true
        let json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(history)) as? [String: [String: Bool]])
        #expect(
            json == [
                "accessibility": ["asked": true, "seenGranted": false],
                "screen-recording": ["asked": false, "seenGranted": true],
            ])
        #expect(try JSONDecoder().decode(PermissionHistory.self, from: JSONEncoder().encode(history)) == history)
    }

    @Test("a missing or unreadable record reads as never asked, and unknown fields are written back", .tags(.negative))
    func historyDefaultsAndOtherFields() throws {
        let read = try JSONDecoder().decode(
            PermissionHistory.self,
            from: Data(
                #"{"accessibility": "yes", "location": {"asked": true}, "screen-recording": {"asked": true, "at": 3}}"#
                    .utf8))
        #expect(read[.accessibility] == PermissionRecord(asked: false, seenGranted: false))
        #expect(read[.screenRecording].asked)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(read)) as? NSDictionary
        #expect(written?["location"] as? NSDictionary == ["asked": true])
        #expect((written?["screen-recording"] as? NSDictionary)?["at"] as? Int == 3)
    }
}
