import Foundation
import NookBarCore
import Testing

/// Export and import of profiles (PROF-04, R4 of SPEC-FURL-2026-11-09-010): the envelope, every check, all or nothing.
@Suite("Profile transfer")
struct ProfileTransferTests {
    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(text: "com.example." + name))
    }

    /// IDs 1, 2, 3… in turn.
    private final class Counter {
        var next: UInt8 = 0

        func id() -> UUID {
            next += 1
            return UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, next))
        }
    }

    private func file(_ profiles: String, version: Int = 1, extra: String = "") -> Data {
        Data(#"{"format": "nookbar-profiles", "version": \#(version), \#(extra) "profiles": [\#(profiles)]}"#.utf8)
    }

    private func profile(
        _ name: String = "Work", symbol: String = "briefcase",
        arrangement: String = #"{"visible": ["com.example.a"], "hidden": ["com.example.h"], "alwaysHidden": []}"#
    ) -> String {
        #"{"name": "\#(name)", "symbol": "\#(symbol)", "locked": true, "focusAllowlist": ["com.example.a"], "arrangement": \#(arrangement)}"#
    }

    @Test("an export of two profiles imports as two profiles with new IDs, unlocked or locked as they were (R4.a)")
    func roundTrip() throws {
        let everyday = Profile(
            id: UUID(), name: "Everyday", arrangement: Arrangement(visible: [key("a")], hidden: [key("h")]),
            unplaced: [key("h")])
        let work = Profile(
            id: UUID(), name: "Work", symbol: "briefcase", locked: true, focusAllowlist: [key("a")],
            arrangement: Arrangement(visible: [key("a")], alwaysHidden: [key("h")]))
        let data = try ProfileTransfer.export([everyday, work])
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["format"] as? String == "nookbar-profiles")
        #expect(object["version"] as? Int == 1)
        let first = try #require((object["profiles"] as? [[String: Any]])?.first)
        #expect(Set(first.keys) == ["name", "symbol", "locked", "focusAllowlist", "arrangement"])
        let counter = Counter()
        let imported = try ProfileTransfer.profiles(in: data, existing: 0, newID: counter.id).get()
        #expect(
            imported.map(\.id.uuidString) == [
                "00000000-0000-0000-0000-000000000001", "00000000-0000-0000-0000-000000000002",
            ])
        #expect(imported.map(\.name) == ["Everyday", "Work"])
        #expect(imported[0].arrangement == everyday.arrangement)
        #expect(imported[0].unplaced == [])
        #expect(imported[0].symbol == ProfileSymbol.standard)
        #expect(imported[1].locked)
        #expect(imported[1].focusAllowlist == [key("a")])
        #expect(imported[1].arrangement == work.arrangement)
    }

    @Test("a key of an app that is not installed is kept in its zone (R4.b)")
    func absentKey() throws {
        let data = file(profile(arrangement: #"{"visible": ["com.nowhere.app/Thing"]}"#))
        let imported = try ProfileTransfer.profiles(in: data, existing: 0).get()
        #expect(imported.first?.arrangement.visible.map(\.text) == ["com.nowhere.app/Thing"])
    }

    @Test("a file of 1 MB and 1 byte is refused before it is decoded (R4.c)", .tags(.negative))
    func tooLarge() {
        let data = Data(repeating: 0x20, count: ProfileTransfer.largestFile + 1)
        #expect(ProfileTransfer.profiles(in: data, existing: 0) == .failure(.tooLarge))
        #expect(ProfileTransfer.largestFile == 1_048_576)
    }

    @Test(
        "a key in two zones, a name of control characters or version 2 refuses the whole file (R4.d)",
        .tags(.negative))
    func refusedWhole() {
        let twice = file(
            profile() + ", "
                + profile("Home", arrangement: #"{"visible": ["com.example.a"], "hidden": ["com.example.a"]}"#))
        #expect(ProfileTransfer.profiles(in: twice, existing: 0) == .failure(.keyInTwoZones(2)))
        #expect(ProfileTransfer.profiles(in: file(profile("\\u0007\\u0007")), existing: 0) == .failure(.invalidName(1)))
        #expect(
            ProfileTransfer.profiles(in: file(profile(), version: 2), existing: 0) == .failure(.unsupportedVersion(2)))
    }

    @Test("fields outside profiles, as rules or a shell command, are ignored (R4.e)", .tags(.negative))
    func ignoredFields() throws {
        let data = file(
            #"{"name": "Work", "shellCommand": "rm -rf ~", "arrangement": {"visible": []}}"#,
            extra: #""rules": [{"shellCommand": "say hi"}],"#)
        let imported = try ProfileTransfer.profiles(in: data, existing: 0).get()
        #expect(imported.map(\.name) == ["Work"])
        #expect(imported.first?.otherFields == [:])
    }

    @Test("49 profiles and a file of 2 is refused as 51 (R4.f)", .tags(.negative))
    func tooMany() {
        #expect(
            ProfileTransfer.profiles(in: file(profile() + ", " + profile("Home")), existing: 49)
                == .failure(.tooMany(51)))
    }

    @Test("bad JSON, another format, no profile, a bad key, a bad symbol or 501 keys are refused", .tags(.negative))
    func otherRefusals() {
        #expect(ProfileTransfer.profiles(in: Data("{".utf8), existing: 0) == .failure(.unreadable))
        #expect(ProfileTransfer.profiles(in: Data([0xFF, 0xFE]), existing: 0) == .failure(.unreadable))
        #expect(
            ProfileTransfer.profiles(in: Data(#"{"format": "other", "version": 1, "profiles": []}"#.utf8), existing: 0)
                == .failure(.unreadable))
        #expect(ProfileTransfer.profiles(in: file(""), existing: 0) == .failure(.empty))
        #expect(
            ProfileTransfer.profiles(
                in: file(profile(arrangement: #"{"visible": ["com.example/\u0007"]}"#)), existing: 0)
                == .failure(.invalidKey(1)))
        #expect(
            ProfileTransfer.profiles(in: file(profile(symbol: "trash")), existing: 0) == .failure(.invalidSymbol(1)))
        let many = (0...500).map { #""com.example.k\#($0)""# }.joined(separator: ", ")
        #expect(
            ProfileTransfer.profiles(in: file(profile(arrangement: #"{"visible": [\#(many)]}"#)), existing: 0)
                == .failure(.tooManyKeys(1)))
    }

    @Test(
        "SPEC-002 R4.a, R4.c: ProfileTransfer preserves optional ProfileAppearance and clamps out-of-range style values",
        .tags(.negative))
    func appearanceTransfer() throws {
        let appearance = ProfileAppearance(
            style: MenuBarStyle(fill: .solid(.black), cornerRadius: 11, horizontalInset: 6, verticalInset: 3),
            layoutMode: .splitBar)
        let work = Profile(
            name: "Work", symbol: "briefcase", arrangement: Arrangement(visible: [key("a")]), appearance: appearance)
        let plain = Profile(name: "Plain", arrangement: Arrangement(visible: [key("a")]))
        let exported = try ProfileTransfer.export([work, plain])
        let imported = try ProfileTransfer.profiles(in: exported, existing: 0).get()
        #expect(imported.count == 2)
        #expect(imported[0].appearance == appearance)
        #expect(imported[1].appearance == nil)

        let clampedJSON = file(
            #"{"name": "Clamped", "arrangement": {"visible": []}, "appearance": {"layoutMode": "split-bar", "style": {"horizontalInset": 50, "cornerRadius": 99}}}"#
        )
        let clamped = try ProfileTransfer.profiles(in: clampedJSON, existing: 0).get()
        #expect(clamped.first?.appearance?.layoutMode == .splitBar)
        #expect(clamped.first?.appearance?.style.horizontalInset == 16)
        #expect(clamped.first?.appearance?.style.cornerRadius == 20)
    }
}
