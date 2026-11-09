import Foundation
import NookBarCore
import Testing

/// The saved layout: `profiles.json`'s profiles, the one in use, and what a saved reading does to it (R2, R3, D1).
@Suite("Profiles")
struct ProfileTests {
    private let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    private func key(_ name: String) -> ItemKey {
        ItemKey(text: "com.example." + name)!
    }

    @Test("the first saved reading makes one profile, Everyday, with its keys left to right in each zone")
    func firstRecording() {
        let observed = Arrangement(visible: [key("a"), key("b")], hidden: [key("h")], alwaysHidden: [key("x")])
        let set = ProfileSet.recording(observed, into: nil, newID: id)
        #expect(set.profiles.count == 1)
        #expect(set.activeProfile == id)
        #expect(set.active?.id == id)
        #expect(set.active?.name == "Everyday")
        #expect(set.active?.arrangement == observed)
        #expect(set.active?.unplaced == [])
    }

    @Test("a later reading takes its keys' zones and order, and keys it lacks stay at the end of their zones")
    func laterRecording() {
        let saved = ProfileSet.recording(
            Arrangement(visible: [key("a"), key("b")], hidden: [key("m"), key("h")]), into: nil, newID: id)
        let next = ProfileSet.recording(
            Arrangement(visible: [key("b"), key("a")], hidden: [key("n")], alwaysHidden: [key("h")]), into: saved,
            newID: UUID())
        #expect(next.profiles.count == 1)
        #expect(next.active?.id == id)
        #expect(next.active?.arrangement.visible == [key("b"), key("a")])
        #expect(next.active?.arrangement.hidden == [key("n"), key("m")])
        #expect(next.active?.arrangement.alwaysHidden == [key("h")])
    }

    @Test("an unplaced key is recorded where it sits and joins the unplaced list once")
    func unplacedKeys() {
        let first = ProfileSet.recording(
            Arrangement(visible: [key("a")], alwaysHidden: [key("new")]), unplaced: [key("new")], into: nil, newID: id)
        #expect(first.active?.arrangement.alwaysHidden == [key("new")])
        #expect(first.active?.unplaced == [key("new")])
        let again = ProfileSet.recording(
            Arrangement(visible: [key("a")], alwaysHidden: [key("new")]), unplaced: [key("new")], into: first)
        #expect(again.active?.unplaced == [key("new")])
    }

    @Test("recording into a set that holds no profile keeps the set's fields this build does not know (DATA-02)")
    func recordingKeepsOtherFields() {
        let set = ProfileSet(profiles: [], otherFields: ["future": .string("kept")])
        let recorded = ProfileSet.recording(Arrangement(visible: [key("a")]), into: set, newID: id)
        #expect(recorded.otherFields == ["future": .string("kept")])
        #expect(recorded.active?.name == "Everyday")
    }

    @Test("the profile in use is the one activeProfile names, else the first")
    func activeProfile() {
        let first = Profile(id: id, name: "Everyday")
        let second = Profile(id: UUID(), name: "Work")
        #expect(ProfileSet(profiles: [first, second], activeProfile: second.id).active == second)
        #expect(ProfileSet(profiles: [first, second], activeProfile: UUID()).active == first)
        #expect(ProfileSet(profiles: []).active == nil)
    }

    @Test("profiles.json's fields are written and read back, with fields this build does not know at both levels")
    func roundTrip() throws {
        let json = """
            {"activeProfile": "00000000-0000-0000-0000-000000000001", "locked": true, "profiles": [
            {"id": "00000000-0000-0000-0000-000000000001", "name": "Everyday", "symbol": "star",
             "arrangement": {"visible": ["com.example.a"], "hidden": ["com.example.h"], "alwaysHidden": []},
             "unplaced": ["com.example.h"]}]}
            """
        let set = try JSONDecoder().decode(ProfileSet.self, from: Data(json.utf8))
        #expect(set.activeProfile == id)
        #expect(set.otherFields == ["locked": .bool(true)])
        let profile = try #require(set.active)
        #expect(profile.name == "Everyday")
        #expect(profile.arrangement == Arrangement(visible: [key("a")], hidden: [key("h")]))
        #expect(profile.unplaced == [key("h")])
        #expect(profile.otherFields == ["symbol": .string("star")])
        let written = try JSONEncoder().encode(set)
        #expect(try JSONDecoder().decode(ProfileSet.self, from: written) == set)
        let object = try #require(try JSONSerialization.jsonObject(with: written) as? NSDictionary)
        #expect(object["locked"] as? Bool == true)
    }

    @Test("a key that is no key makes profiles.json unreadable, so the store sets it aside", .tags(.negative))
    func badKey() {
        let json = """
            {"profiles": [{"id": "00000000-0000-0000-0000-000000000001", "name": "Everyday",
             "arrangement": {"visible": ["com.example/a\\u0007"]}}]}
            """
        #expect(throws: (any Error).self) { try JSONDecoder().decode(ProfileSet.self, from: Data(json.utf8)) }
    }
}
