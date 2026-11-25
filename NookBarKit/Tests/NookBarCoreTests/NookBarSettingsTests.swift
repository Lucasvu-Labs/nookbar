import Foundation
import NookBarCore
import Testing

@Suite("Settings values")
struct NookBarSettingsTests {
    private func decode(_ json: String) throws -> NookBarSettings {
        try JSONDecoder().decode(NookBarSettings.self, from: Data(json.utf8))
    }

    @Test("a hand-edited unknown section reads as General", .tags(.negative))
    func unknownSection() throws {
        let settings = try decode(#"{"schemaVersion": 1, "settingsWindow": {"section": "bogus"}}"#)
        #expect(settings.settingsWindow.section == .general)
    }

    @Test("a frame below 600 by 400 or past 20,000 pt reads as none", .tags(.negative))
    func badFrames() throws {
        let tiny = try decode(
            #"{"settingsWindow": {"section": "about", "frame": {"x": 0, "y": 0, "width": 100, "height": 80}}}"#)
        #expect(tiny.settingsWindow == SettingsWindowState(section: .about, frame: nil))
        let huge = try decode(
            #"{"settingsWindow": {"section": "about", "frame": {"x": 0, "y": 0, "width": 1e308, "height": 500}}}"#)
        #expect(huge.settingsWindow.frame == nil)
    }

    @Test("missing values read as their defaults, and a good frame stays")
    func defaultsAndFrames() throws {
        #expect(try decode("{}") == .defaults)
        let frame = ScreenRect(x: 100, y: 200, width: 700, height: 500)
        let data = try JSONEncoder().encode(
            NookBarSettings(settingsWindow: SettingsWindowState(section: .about, frame: frame)))
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data).settingsWindow.frame == frame)
    }

    @Test("fields this build does not know are written back as they were, at both levels", .tags(.negative))
    func keepsOtherFields() throws {
        let settings = try decode(
            #"""
            {"schemaVersion": 1, "hotkeys": {"toggle": "ctrl-opt-h", "enabled": true}, "limit": 3, "ratio": 0.5,
             "names": ["a", null], "settingsWindow": {"section": "about", "sidebarWidth": 220}}
            """#)
        #expect(settings.settingsWindow.section == .about)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? NSDictionary
        let expected =
            try JSONSerialization.jsonObject(
                with: Data(
                    #"""
                    {"hotkeys": {"toggle": "ctrl-opt-h", "enabled": true}, "limit": 3, "ratio": 0.5,
                     "names": ["a", null], "settingsWindow": {"section": "about", "sidebarWidth": 220},
                     "welcome": {"done": false, "step": "about"},
                     "permissions": {"accessibility": {"asked": false, "seenGranted": false},
                                     "screen-recording": {"asked": false, "seenGranted": false},
                                     "location": {"asked": false, "seenGranted": false},
                                     "bluetooth": {"asked": false, "seenGranted": false}},
                     "menuBar": {"iconStyle": "nookbar", "dividerLines": false, "autoCollapse": true,
                                 "autoCollapseDelay": 5, "zonesAtQuit": {"hidden": true, "alwaysHidden": true},
                                 "newItemZone": "hidden", "revealOnHover": true, "revealOnClick": true,
                                 "revealOnScroll": true, "hoverDelay": 300, "iconHidden": false,
                                 "moveFromNotch": false, "showsHiddenWithRoom": true, "displays": [],
                                 "dividerGap": "blank"},
                     "secondaryBar": {"itemPictures": false},
                     "shortcuts": {"toggleHidden": null, "toggleAlwaysHidden": null, "secondaryBar": null,
                                   "quickSearch": {"keyCode": 49, "modifiers": ["shift", "command"]},
                                   "hideIcon": null, "focusMode": null, "navigate": null, "items": [], "profiles": []},
                     "profiles": {},
                     "appearance": {"style": {"fill": {"kind": "none"}, "cornerRadius": 0, "borderWidth": 0,
                                              "borderColor": {"red": 1, "green": 1, "blue": 1, "alpha": 0.25},
                                              "shadow": false},
                                    "perDisplay": false, "displays": [], "pills": false,
                                    "measureMenuBar": false},
                     "rules": {"checkIconChanges": false},
                     "layoutUnsettled": false}
                    """#.utf8)) as? NSDictionary
        #expect(written == expected)
    }

    @Test("a settings.json from slice 1 reads with the welcome not done and no permission asked")
    func sliceOneFile() throws {
        let settings = try decode(#"{"schemaVersion": 1, "settingsWindow": {"section": "about"}}"#)
        #expect(settings.settingsWindow.section == .about)
        #expect(settings.welcome == WelcomeState(done: false, step: .about))
        #expect(settings.permissions == PermissionHistory())
    }

    @Test(
        "the menu bar settings default to the logo, no lines, auto-collapse after 5 s and every zone shown until a quit"
    )
    func menuBarDefaults() throws {
        let settings = try decode(#"{"schemaVersion": 1, "settingsWindow": {"section": "about"}}"#)
        #expect(settings.menuBar == MenuBarSettings())
        #expect(settings.menuBar.iconStyle == .nookBar)
        #expect(!settings.menuBar.dividerLines)
        #expect(settings.menuBar.dividerLinesChosen == nil)
        #expect(settings.menuBar.autoCollapse)
        #expect(settings.menuBar.autoCollapseDelay == 5)
        #expect(settings.menuBar.zonesAtQuit == .allShown)
        #expect(settings.menuBar.newItemZone == .hidden)
        #expect(!settings.layoutUnsettled)
    }

    @Test(
        "R4.a to R4.d of SPEC-FURL-2026-11-24-005: dividerLines defaults off and migrates unchosen true, while chosen values persist",
        .tags(.negative))
    func dividerLinesChosenMigrationAndBackup() throws {
        let legacyTrue = try decode(#"{"menuBar": {"dividerLines": true}}"#)
        #expect(!legacyTrue.menuBar.dividerLines)
        #expect(legacyTrue.menuBar.dividerLinesChosen == nil)

        let chosenTrue = try decode(#"{"menuBar": {"dividerLines": true, "dividerLinesChosen": true}}"#)
        #expect(chosenTrue.menuBar.dividerLines)
        #expect(chosenTrue.menuBar.dividerLinesChosen == true)

        let chosenFalse = try decode(#"{"menuBar": {"dividerLines": false, "dividerLinesChosen": true}}"#)
        #expect(!chosenFalse.menuBar.dividerLines)
        #expect(chosenFalse.menuBar.dividerLinesChosen == true)

        let directTrue = NookBarSettings(menuBar: MenuBarSettings(dividerLines: true))
        #expect(directTrue.menuBar.dividerLinesChosen == true)
        let encoded = try JSONEncoder().encode(directTrue)
        let roundTripped = try JSONDecoder().decode(NookBarSettings.self, from: encoded)
        #expect(roundTripped.menuBar.dividerLines)
        #expect(roundTripped.menuBar.dividerLinesChosen == true)

        let backupData = try NookBarBackup.export(BackupSnapshot(settings: directTrue))
        let imported = try NookBarBackup.read(backupData).get()
        #expect(imported.settings.menuBar.dividerLines)
        #expect(imported.settings.menuBar.dividerLinesChosen == true)
    }

    @Test("a hand-edited menu bar reads safely: delay 999 is 60, an unknown icon is the logo", .tags(.negative))
    func menuBarHandEdited() throws {
        let settings = try decode(
            #"""
            {"schemaVersion": 1, "layoutUnsettled": true, "menuBar": {"iconStyle": "bogus", "autoCollapseDelay": 999,
            "dividerLines": false, "autoCollapse": false, "zonesAtQuit": {"hidden": true}, "pills": 3,
            "newItemZone": "bogus"}}
            """#)
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        #expect(settings.menuBar.iconStyle == .nookBar)
        #expect(settings.menuBar.autoCollapseDelay == 60)
        #expect(!settings.menuBar.dividerLines)
        #expect(!settings.menuBar.autoCollapse)
        #expect(settings.menuBar.zonesAtQuit == hiddenShown)
        #expect(settings.menuBar.otherFields == ["pills": .integer(3)])
        #expect(settings.menuBar.newItemZone == .hidden)
        #expect(settings.layoutUnsettled)
        let low = try decode(#"{"menuBar": {"autoCollapseDelay": 0}}"#)
        #expect(low.menuBar.autoCollapseDelay == 1)
    }

    @Test("the menu bar settings and the unsettled layout are written and read back")
    func menuBarRoundTrip() throws {
        var settings = NookBarSettings.defaults
        settings.menuBar.iconStyle = .chevron
        settings.menuBar.dividerLines = false
        settings.menuBar.autoCollapseDelay = 12
        settings.menuBar.zonesAtQuit = .allShown
        settings.menuBar.newItemZone = .alwaysHidden
        settings.layoutUnsettled = true
        let data = try JSONEncoder().encode(settings)
        let written = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect(
            written["menuBar"] as? NSDictionary == [
                "iconStyle": "chevron", "dividerLines": false, "autoCollapse": true, "autoCollapseDelay": 12,
                "zonesAtQuit": ["hidden": true, "alwaysHidden": true], "newItemZone": "always-hidden",
                "revealOnHover": true, "revealOnClick": true, "revealOnScroll": true, "hoverDelay": 300,
                "iconHidden": false, "moveFromNotch": false, "showsHiddenWithRoom": true, "displays": [],
                "dividerGap": "blank",
            ])
        #expect(written["layoutUnsettled"] as? Bool == true)
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data) == settings)
    }

    @Test("R1.a of SPEC-FURL-2026-11-19-002: a menu bar without the divider gap reads Blank and keeps its other fields")
    func dividerGapMissing() throws {
        let settings = try decode(#"{"menuBar": {"iconStyle": "chevron", "dividerLines": false}}"#)
        #expect(settings.menuBar.dividerGap == .blank)
        #expect(settings.menuBar.iconStyle == .chevron)
        #expect(!settings.menuBar.dividerLines)
        #expect(settings.menuBar.otherFields.isEmpty)
    }

    @Test("R1.b of SPEC-FURL-2026-11-19-002: the Arrow gap is written and read back")
    func dividerGapRoundTrip() throws {
        var settings = NookBarSettings.defaults
        settings.menuBar.dividerGap = .arrow
        let data = try JSONEncoder().encode(settings)
        let written = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect((written["menuBar"] as? NSDictionary)?["dividerGap"] as? String == "arrow")
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data).menuBar.dividerGap == .arrow)
    }

    @Test(
        "R1.c of SPEC-FURL-2026-11-19-002: an unknown divider gap reads Blank, never as another field", .tags(.negative)
    )
    func dividerGapUnknown() throws {
        for value in [#""zigzag""#, "7", "null"] {
            let settings = try decode(#"{"menuBar": {"dividerGap": \#(value)}}"#)
            #expect(settings.menuBar.dividerGap == .blank)
            #expect(settings.menuBar.otherFields["dividerGap"] == nil)
        }
    }

    @Test("R2: moving items out from under the notch is off until the user turns it on, and is written and read back")
    func moveFromNotch() throws {
        #expect(!(try decode(#"{"schemaVersion": 1}"#)).menuBar.moveFromNotch)
        #expect(!(try decode(#"{"menuBar": {"moveFromNotch": "yes"}}"#)).menuBar.moveFromNotch)
        var settings = NookBarSettings.defaults
        settings.menuBar.moveFromNotch = true
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data).menuBar.moveFromNotch)
    }

    @Test(
        "R6.a of SPEC-FURL-2026-11-20-003: Hidden shows where it fits until the user turns it off, and the choice is kept"
    )
    func showsHiddenWithRoom() throws {
        #expect(NookBarSettings.defaults.menuBar.showsHiddenWithRoom)
        #expect(try decode(#"{"schemaVersion": 1}"#).menuBar.showsHiddenWithRoom)
        #expect(try decode(#"{"menuBar": {"showsHiddenWithRoom": "no"}}"#).menuBar.showsHiddenWithRoom)
        var settings = NookBarSettings.defaults
        settings.menuBar.showsHiddenWithRoom = false
        let data = try JSONEncoder().encode(settings)
        let written = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect((written["menuBar"] as? NSDictionary)?["showsHiddenWithRoom"] as? Bool == false)
        #expect(!(try JSONDecoder().decode(NookBarSettings.self, from: data)).menuBar.showsHiddenWithRoom)
    }

    @Test("R7, R8.b: the style is Apple's look until the user picks one, and a style is written and read back")
    func appearance() throws {
        #expect(try decode(#"{"schemaVersion": 1}"#).appearance == StyleSettings())
        #expect(!(try decode(#"{"appearance": 7}"#)).appearance.isOn)
        var settings = NookBarSettings.defaults
        settings.appearance.shared = MenuBarStyle(
            fill: .gradient(StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6), .white), cornerRadius: 12,
            borderWidth: 2, shadow: true)
        settings.appearance.perDisplay = true
        settings.appearance.set(
            MenuBarStyle(fill: .material(.hud)), for: DisplayKey(uuid: "37D8832A-2D66-4A47-9B5A-7F0C2B5E8E01"),
            name: "Studio Display")
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data) == settings)
        let written = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let appearance = try #require(written["appearance"] as? [String: Any])
        #expect(Set(appearance.keys) == ["style", "perDisplay", "displays", "pills", "measureMenuBar"])
    }

    @Test("R3.a: a display's record, with a field this build does not know, is read and written back as it was")
    func displayRecordsRoundTrip() throws {
        let settings = try decode(
            #"""
            {"schemaVersion": 1, "menuBar": {"displays": [{"display": "5a1e0000-0000-4000-8000-00000000000a",
            "zones": {"hidden": true, "alwaysHidden": false}, "autoCollapse": "off", "colour": "teal"}]}}
            """#)
        let key = try #require(DisplayKey(uuid: "5A1E0000-0000-4000-8000-00000000000A"))
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        #expect(
            settings.menuBar.displays.records == [
                DisplayRecord(
                    display: key, zones: hiddenShown, autoCollapse: .off, otherFields: ["colour": .string("teal")])
            ])
        let data = try JSONEncoder().encode(settings)
        let written = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let menuBar = try #require(written["menuBar"] as? NSDictionary)
        #expect(
            menuBar["displays"] as? NSArray == [
                [
                    "display": "5A1E0000-0000-4000-8000-00000000000A",
                    "zones": ["hidden": true, "alwaysHidden": false],
                    "autoCollapse": "off", "colour": "teal",
                ]
            ])
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data) == settings)
    }

    @Test(
        "R3.b: of 17 records 16 are kept; one without a UUID is left out; an unknown choice is Same as all displays",
        .tags(.negative))
    func displayRecordsHandEdited() throws {
        let many = (1...17).map { index in
            #"{"display": "00000000-0000-0000-0000-\#(String(format: "%012d", index))"}"#
        }
        let settings = try decode(#"{"menuBar": {"displays": [\#(many.joined(separator: ","))]}}"#)
        #expect(settings.menuBar.displays.count == 16)
        let odd = try decode(
            #"""
            {"menuBar": {"displays": [{"display": "built-in", "autoCollapse": "on"},
            {"display": "5A1E0000-0000-4000-8000-00000000000B", "autoCollapse": "sometimes"}, 3]}}
            """#)
        let key = try #require(DisplayKey(uuid: "5A1E0000-0000-4000-8000-00000000000B"))
        #expect(odd.menuBar.displays.records == [DisplayRecord(display: key, autoCollapse: .sameAsAll)])
        let notAList = try decode(#"{"menuBar": {"displays": {"a": 1}, "iconStyle": "chevron"}}"#)
        #expect(notAList.menuBar.displays.count == 0)
        #expect(notAList.menuBar.iconStyle == .chevron)
    }

    @Test("the welcome and the permission history are written and read back")
    func welcomeAndPermissions() throws {
        var settings = NookBarSettings.defaults
        settings.welcome = WelcomeState(done: false, step: .permissions)
        settings.permissions[.accessibility].asked = true
        settings.permissions[.screenRecording].seenGranted = true
        let data = try JSONEncoder().encode(settings)
        let written = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect(written["welcome"] as? NSDictionary == ["done": false, "step": "permissions"])
        #expect(
            written["permissions"] as? NSDictionary == [
                "accessibility": ["asked": true, "seenGranted": false],
                "screen-recording": ["asked": false, "seenGranted": true],
                "location": ["asked": false, "seenGranted": false],
                "bluetooth": ["asked": false, "seenGranted": false],
            ])
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data) == settings)
    }

    @Test("item pictures are off until the user turns them on, and the setting is written and read back (R2)")
    func secondaryBarSettings() throws {
        #expect(!NookBarSettings.defaults.secondaryBar.itemPictures)
        #expect(NookBarSettings.defaults.secondaryBar.itemPicturesChosen == nil)
        var settings = NookBarSettings.defaults
        settings.secondaryBar.itemPictures = true
        let data = try JSONEncoder().encode(settings)
        let written = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect(written["secondaryBar"] as? NSDictionary == ["itemPictures": true])
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data) == settings)

        settings.secondaryBar.itemPictures = false
        settings.secondaryBar.itemPicturesChosen = true
        let chosenData = try JSONEncoder().encode(settings)
        let chosenWritten = try #require(try JSONSerialization.jsonObject(with: chosenData) as? NSDictionary)
        #expect(
            chosenWritten["secondaryBar"] as? NSDictionary == [
                "itemPictures": false, "itemPicturesChosen": true,
            ])
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: chosenData) == settings)

        #expect(!NookBarSettings.defaults.secondaryBar.alwaysShow)
        settings.secondaryBar.alwaysShow = true
        let alwaysData = try JSONEncoder().encode(settings)
        let alwaysWritten = try #require(try JSONSerialization.jsonObject(with: alwaysData) as? NSDictionary)
        #expect(
            alwaysWritten["secondaryBar"] as? NSDictionary == [
                "itemPictures": false, "itemPicturesChosen": true, "alwaysShow": true,
            ])
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: alwaysData).secondaryBar.alwaysShow)
    }

    @Test("a hand-edited secondary bar reads safely and keeps what this build does not know", .tags(.negative))
    func secondaryBarHandEdited() throws {
        let odd = try decode(#"{"secondaryBar": {"itemPictures": "yes", "alwaysShow": "maybe", "rows": 2}}"#)
        #expect(!odd.secondaryBar.itemPictures)
        #expect(!odd.secondaryBar.alwaysShow)
        #expect(odd.secondaryBar.otherFields == ["rows": .integer(2)])
        let on = try decode(#"{"secondaryBar": {"itemPictures": true}}"#)
        #expect(on.secondaryBar.itemPictures)
        #expect(!on.secondaryBar.alwaysShow)
    }

    @Test("the profile to return to after a Focus and the mode on are written and read back (R3, R10)")
    func profileState() throws {
        #expect(NookBarSettings.defaults.profiles.focusFilterReturn == nil)
        #expect(NookBarSettings.defaults.profiles.mode == nil)
        var settings = NookBarSettings.defaults
        let everyday = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        settings.profiles.focusFilterReturn = everyday
        settings.profiles.mode = .cleanSetup
        let data = try JSONEncoder().encode(settings)
        let written = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect(
            written["profiles"] as? NSDictionary == [
                "focusFilterReturn": everyday.uuidString, "mode": "clean-setup",
            ])
        #expect(try JSONDecoder().decode(NookBarSettings.self, from: data) == settings)
    }

    @Test("a hand-edited profile state reads as none and keeps what this build does not know", .tags(.negative))
    func profileStateHandEdited() throws {
        let odd = try decode(#"{"profiles": {"focusFilterReturn": "nope", "mode": "party", "note": 1}}"#)
        #expect(odd.profiles.focusFilterReturn == nil)
        #expect(odd.profiles.mode == nil)
        #expect(odd.profiles.otherFields == ["note": .integer(1)])
    }
}
