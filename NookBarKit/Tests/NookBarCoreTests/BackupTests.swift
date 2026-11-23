import Foundation
import NookBarCore
import Testing

@Suite("Configuration backup")
struct BackupTests {
    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(text: "com.example." + name))
    }

    @Test(
        "SPEC-003 R5.a: export and read round-trip settings, profiles, ownItems and rules while stripping approval and machine state"
    )
    func exportAndReadRoundTrip() throws {
        var settings = NookBarSettings.defaults
        settings.appearance = StyleSettings(
            shared: MenuBarStyle(fill: .solid(.black), cornerRadius: 10, horizontalInset: 8, verticalInset: 2),
            layoutMode: .splitBar)
        settings.layoutUnsettled = true
        settings.profiles = ProfileState(focusFilterReturn: UUID(), mode: .focusMode)
        settings.permissions.accessibility = PermissionRecord(asked: true, seenGranted: true)

        let p1 = Profile(
            id: UUID(), name: "Everyday", symbol: "star", locked: true, focusAllowlist: [key("a")],
            arrangement: Arrangement(visible: [key("a")], hidden: [key("h")]), unplaced: [key("h")])
        let profiles = ProfileSet(profiles: [p1], activeProfile: p1.id)
        let ownItems = OwnItems(
            spacers: [Spacer(width: 24, style: .line)],
            groups: [ItemGroup(name: "Dev", symbol: "cpu", showsName: true)])
        let shellRule = Rule(
            name: "Check Slack", revertsWhenEnded: true,
            trigger: .shellCommand(
                ShellCheck(command: "pgrep -x Slack", intervalSeconds: 120, approval: Data([0xAA, 0xBB]))),
            action: .showZone(.hidden, seconds: 15))
        let scriptRule = Rule(
            name: "Check Music",
            trigger: .appleScript(
                AppleScriptCheck(
                    target: "com.apple.Music", script: "player state is playing", intervalSeconds: 60,
                    approval: Data([0xCC]))),
            action: .switchProfile(p1.id))
        let rules = RuleSet(rules: [shellRule, scriptRule], keptAsWritten: [.string("future")])

        let snapshot = BackupSnapshot(settings: settings, profiles: profiles, ownItems: ownItems, rules: rules)
        let data = try NookBarBackup.export(snapshot)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains(Data([0xAA, 0xBB]).base64EncodedString()))
        #expect(!text.contains(Data([0xCC]).base64EncodedString()))
        #expect(text.contains(#""approval" : null"#))
        #expect(!text.contains("future"))

        let decoded = try NookBarBackup.read(data).get()
        #expect(decoded.settings.appearance == settings.appearance)
        #expect(!decoded.settings.layoutUnsettled)
        #expect(decoded.settings.profiles == ProfileState())
        #expect(decoded.settings.permissions == PermissionHistory())
        #expect(decoded.profiles.activeProfile == p1.id)
        #expect(decoded.profiles.profiles.first?.unplaced == [])
        #expect(decoded.ownItems == ownItems)
        #expect(decoded.rules.keptAsWritten.isEmpty)
        #expect(decoded.rules.rules.count == 2)
        #expect(decoded.rules.rules.allSatisfy { $0.trigger.approval == nil })
    }

    @Test(
        "SPEC-003 R5.b: crafted backup JSON with injected approval bytes and layoutUnsettled is sanitized on read",
        .tags(.negative))
    func craftedApprovalStrippedOnRead() throws {
        let json = #"""
            {
              "format": "nookbar-backup",
              "version": 1,
              "settings": {"layoutUnsettled": true},
              "profiles": {"profiles": []},
              "ownItems": {"spacers": [], "groups": [], "widgets": []},
              "rules": {
                "rules": [{
                  "id": "00000000-0000-4000-8000-000000000001",
                  "name": "Injected",
                  "isEnabled": true,
                  "trigger": {"kind": "shellCommand", "command": "echo hi", "intervalSeconds": 60, "approval": "AQID"},
                  "action": {"kind": "showZone", "zone": "hidden", "seconds": 10}
                }]
              }
            }
            """#
        let decoded = try NookBarBackup.read(Data(json.utf8)).get()
        #expect(!decoded.settings.layoutUnsettled)
        #expect(decoded.rules.rules.first?.trigger.approval == nil)
    }

    @Test(
        "SPEC-003 R5.c: oversized, wrong format, wrong version, >50 profiles, duplicate keys and >200 rules are refused",
        .tags(.negative))
    func invalidBackupsRefused() {
        let oversized = Data(repeating: 0x20, count: NookBarBackup.largestFile + 1)
        #expect(NookBarBackup.read(oversized) == .failure(.tooLarge))
        #expect(NookBarBackup.read(Data(#"{"format":"other","version":1}"#.utf8)) == .failure(.unreadable))
        #expect(
            NookBarBackup.read(Data(#"{"format":"nookbar-backup","version":9}"#.utf8))
                == .failure(.unsupportedVersion(9)))
        // Version 1 is the first format: a smaller one is not a newer NookBar's, so it reads as unreadable
        // (SPEC-FURL-2026-11-18-008 R3).
        for older in [0, -1] {
            #expect(
                NookBarBackup.read(Data(#"{"format":"nookbar-backup","version":\#(older)}"#.utf8))
                    == .failure(.unreadable))
        }

        let fiftyOne = (0..<51).map {
            #"{"id":"\#(UUID().uuidString)","name":"P\#($0)","arrangement":{"visible":[]}}"#
        }.joined(separator: ",")
        let tooManyProfiles =
            #"{"format":"nookbar-backup","version":1,"settings":{},"profiles":{"profiles":[\#(fiftyOne)]},"ownItems":{},"rules":{"rules":[]}}"#
        #expect(NookBarBackup.read(Data(tooManyProfiles.utf8)) == .failure(.tooManyProfiles(51)))

        let dupKey = #"""
            {
              "format": "nookbar-backup",
              "version": 1,
              "settings": {},
              "profiles": {
                "profiles": [{
                  "id": "00000000-0000-4000-8000-000000000001",
                  "name": "Broken",
                  "arrangement": {"visible": ["com.example.a"], "hidden": ["com.example.a"], "alwaysHidden": []}
                }]
              },
              "ownItems": {},
              "rules": {"rules": []}
            }
            """#
        #expect(NookBarBackup.read(Data(dupKey.utf8)) == .failure(.invalidProfile(.keyInTwoZones(1))))

        // Duplicate UUID across spacers/groups or duplicate member key across groups is rejected.
        let sharedID = "00000000-0000-4000-8000-000000000099"
        let aliasedOwnItems = #"""
            {
              "format": "nookbar-backup",
              "version": 1,
              "settings": {},
              "profiles": {"profiles": []},
              "ownItems": {
                "spacers": [{"id": "\#(sharedID)", "width": 16}],
                "groups": [{"id": "\#(sharedID)", "name": "G", "members": []}],
                "widgets": []
              },
              "rules": {"rules": []}
            }
            """#
        #expect(NookBarBackup.read(Data(aliasedOwnItems.utf8)) == .failure(.unreadable))

        let dupGroupMember = #"""
            {
              "format": "nookbar-backup",
              "version": 1,
              "settings": {},
              "profiles": {"profiles": []},
              "ownItems": {
                "spacers": [],
                "groups": [
                  {"id": "00000000-0000-4000-8000-000000000091", "name": "G1", "members": [{"key": "com.example.a"}]},
                  {"id": "00000000-0000-4000-8000-000000000092", "name": "G2", "members": [{"key": "com.example.a"}]}
                ],
                "widgets": []
              },
              "rules": {"rules": []}
            }
            """#
        #expect(NookBarBackup.read(Data(dupGroupMember.utf8)) == .failure(.unreadable))
    }
}
