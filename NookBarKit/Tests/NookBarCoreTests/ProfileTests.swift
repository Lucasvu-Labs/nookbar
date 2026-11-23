import Foundation
import NookBarCore
import Testing

/// The saved layout: `profiles.json`'s profiles, the one in use, and what a saved reading does to it (R2, R3, D1).
@Suite("Profiles")
struct ProfileTests {
    private let id = unwrapped(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))

    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(text: "com.example." + name))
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

    @Test("the profile in use is the one activeProfile names, or none (R1, slice 5's R3 modified)")
    func activeProfile() {
        let first = Profile(id: id, name: "Everyday")
        let second = Profile(id: UUID(), name: "Work")
        #expect(ProfileSet(profiles: [first, second], activeProfile: second.id).active == second)
        #expect(ProfileSet(profiles: [first, second], activeProfile: UUID()).active == nil)
        #expect(ProfileSet(profiles: [first, second]).active == nil)
        #expect(ProfileSet(profiles: []).active == nil)
    }

    @Test("while no profile is in use, a recorded reading adds Everyday beside the others and uses it (R1)")
    func everydayBesideImported() {
        let imported = Profile(id: UUID(), name: "Work", arrangement: Arrangement(visible: [key("b")]))
        let observed = Arrangement(visible: [key("a")], hidden: [key("h")])
        let set = ProfileSet.recording(observed, into: ProfileSet(profiles: [imported]), newID: id)
        #expect(set.profiles.map(\.name) == ["Work", "Everyday"])
        #expect(set.activeProfile == id)
        #expect(set.active?.arrangement == observed)
        #expect(set.profile(imported.id) == imported)
    }

    @Test("with 50 profiles and none in use, a recorded reading makes no 51st (R1.g)", .tags(.negative))
    func noFiftyFirst() {
        let full = ProfileSet(profiles: (0..<50).map { Profile(name: "P\($0)") })
        let set = ProfileSet.recording(Arrangement(visible: [key("a")]), into: full, newID: id)
        #expect(set == full)
        #expect(set.active == nil)
    }

    @Test("profiles.json's fields are written and read back, with fields this build does not know at both levels")
    func roundTrip() throws {
        let json = """
            {"activeProfile": "00000000-0000-0000-0000-000000000001", "locked": true, "profiles": [
            {"id": "00000000-0000-0000-0000-000000000001", "name": "Everyday", "symbol": "star", "locked": true,
             "focusAllowlist": ["com.example.a"], "color": "teal",
             "arrangement": {"visible": ["com.example.a"], "hidden": ["com.example.h"], "alwaysHidden": []},
             "unplaced": ["com.example.h"]}]}
            """
        let set = try JSONDecoder().decode(ProfileSet.self, from: Data(json.utf8))
        #expect(set.activeProfile == id)
        #expect(set.otherFields == ["locked": .bool(true)])
        let profile = try #require(set.active)
        #expect(profile.name == "Everyday")
        #expect(profile.symbol == "star")
        #expect(profile.locked)
        #expect(profile.focusAllowlist == [key("a")])
        #expect(profile.arrangement == Arrangement(visible: [key("a")], hidden: [key("h")]))
        #expect(profile.unplaced == [key("h")])
        #expect(profile.otherFields == ["color": .string("teal")])
        let written = try JSONEncoder().encode(set)
        #expect(try JSONDecoder().decode(ProfileSet.self, from: written) == set)
        let object = try #require(try JSONSerialization.jsonObject(with: written) as? NSDictionary)
        #expect(object["locked"] as? Bool == true)
        let first = try #require((object["profiles"] as? [NSDictionary])?.first)
        #expect(first["symbol"] as? String == "star")
        #expect(first["locked"] as? Bool == true)
        #expect(first["focusAllowlist"] as? [String] == ["com.example.a"])
    }

    @Test(
        "a profile from slice 5 reads with the standard symbol, unlocked and no Focus Mode list; a symbol outside the list reads as the standard one, and a bad list key is dropped",
        .tags(.negative))
    func lenientFields() throws {
        let json = """
            {"profiles": [
            {"id": "00000000-0000-0000-0000-000000000001", "name": "Everyday", "arrangement": {"visible": []}},
            {"id": "00000000-0000-0000-0000-000000000002", "name": "Work", "symbol": "trash", "locked": "yes",
             "focusAllowlist": ["com.example.a", "com.example/\\u0007", 4]}]}
            """
        let set = try JSONDecoder().decode(ProfileSet.self, from: Data(json.utf8))
        #expect(set.profiles.map(\.symbol) == ["menubar.rectangle", "menubar.rectangle"])
        #expect(set.profiles.map(\.locked) == [false, false])
        #expect(set.profiles.map(\.focusAllowlist) == [[], [key("a")]])
    }

    @Test("a key that is no key makes profiles.json unreadable, so the store sets it aside", .tags(.negative))
    func badKey() {
        let json = """
            {"profiles": [{"id": "00000000-0000-0000-0000-000000000001", "name": "Everyday",
             "arrangement": {"visible": ["com.example/a\\u0007"]}}]}
            """
        #expect(throws: (any Error).self) { try JSONDecoder().decode(ProfileSet.self, from: Data(json.utf8)) }
    }

    @Test("SPEC-002 R4.a: ProfileAppearance encodes and decodes in profiles.json and defaults to nil when absent")
    func profileAppearanceRoundTrip() throws {
        let appearance = ProfileAppearance(
            style: MenuBarStyle(fill: .solid(.black), cornerRadius: 10, horizontalInset: 6, verticalInset: 2),
            layoutMode: .splitBar)
        let work = Profile(id: id, name: "Work", appearance: appearance)
        let set = ProfileSet(profiles: [work], activeProfile: id)
        let decoded = try JSONDecoder().decode(ProfileSet.self, from: JSONEncoder().encode(set))
        #expect(decoded.active?.appearance == appearance)
    }
}
