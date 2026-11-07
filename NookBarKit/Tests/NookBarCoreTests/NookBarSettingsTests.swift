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
                     "names": ["a", null], "settingsWindow": {"section": "about", "sidebarWidth": 220}}
                    """#.utf8)) as? NSDictionary
        #expect(written == expected)
    }
}
