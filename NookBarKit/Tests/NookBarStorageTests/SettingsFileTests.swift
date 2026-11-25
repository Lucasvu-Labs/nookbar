import Darwin
import Foundation
import NookBarCore
import NookBarStorage
import Testing

@MainActor
@Suite("Settings file")
struct SettingsFileTests {
    private func store(_ folder: borrowing TemporaryFolder) throws -> DataStore {
        let store = DataStore(folder: folder.data)
        _ = try store.prepare()
        return store
    }

    private func settings(_ section: SettingsSection) -> NookBarSettings {
        NookBarSettings(settingsWindow: SettingsWindowState(section: section))
    }

    /// The inode of `settings.json`, which every save replaces, or nil while there is no file.
    private func inode(_ folder: borrowing TemporaryFolder) -> UInt64? {
        var info = stat()
        return stat(folder.url("settings.json").path, &info) == 0 ? UInt64(info.st_ino) : nil
    }

    /// Waits up to `limit` for `condition`, checking every 20 ms.
    private func wait(upTo limit: Duration, for condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test("three changes within 200 ms are saved once, with the last value, 300 ms after the last")
    func savesOnceAfterQuiet() async throws {
        let folder = try TemporaryFolder()
        let file = SettingsFile(store: try store(folder))
        file.update(settings(.about))
        try await Task.sleep(for: .milliseconds(100))
        file.update(settings(.general))
        try await Task.sleep(for: .milliseconds(100))
        file.update(settings(.about))
        try await Task.sleep(for: .milliseconds(100))
        #expect(inode(folder) == nil)
        #expect(await wait(upTo: .seconds(2)) { inode(folder) != nil })
        let written = inode(folder)
        try await Task.sleep(for: .milliseconds(500))
        #expect(inode(folder) == written)
        #expect(folder.text("settings.json")?.contains(#""section" : "about""#) == true)
        #expect(file.settings == settings(.about))
    }

    @Test("a change made just before quitting is saved when NookBar quits")
    func flushSavesAtOnce() throws {
        let folder = try TemporaryFolder()
        let file = SettingsFile(store: try store(folder))
        file.update(settings(.about))
        file.flush()
        #expect(folder.text("settings.json")?.contains(#""section" : "about""#) == true)
    }

    @Test("a change back to what the file holds writes nothing", .tags(.negative))
    func unchangedWritesNothing() async throws {
        let folder = try TemporaryFolder()
        let store = try store(folder)
        try store.save(settings(.about), to: .settings, version: 1)
        let before = inode(folder)
        let file = SettingsFile(store: store)
        #expect(file.settings == settings(.about))
        file.update(settings(.about))
        try await Task.sleep(for: .milliseconds(600))
        file.flush()
        #expect(inode(folder) == before)
    }

    @Test("an unreadable settings.json starts with defaults and names its set-aside copy", .tags(.negative))
    func unreadableFile() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write("{", to: "settings.json")
        let file = SettingsFile(store: try store(folder))
        #expect(file.settings == .defaults)
        #expect(file.setAside?.file == .settings)
    }

    @Test("a save that fails is reported, and the change stays in memory", .tags(.negative))
    func failedSave() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write("draft", to: "Draft-2026-11")
        try folder.write("[1]", to: "settings.json")
        var errors: [any Error] = []
        let file = SettingsFile(store: try store(folder)) { errors.append($0) }
        file.update(settings(.about))
        file.flush()
        #expect(errors.count == 1)
        #expect(file.settings == settings(.about))
        #expect(folder.text("settings.json") == "[1]")
    }

    @Test("a hand-edited unknown section is read as General and the file is written again", .tags(.negative))
    func repairsHandEdits() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write(#"{"schemaVersion": 1, "settingsWindow": {"section": "bogus"}}"#, to: "settings.json")
        let file = SettingsFile(store: try store(folder))
        #expect(file.settings.settingsWindow.section == .general)
        #expect(folder.text("settings.json")?.contains(#""section" : "general""#) == true)
    }

    @Test("a file that already says what NookBar would write is left alone", .tags(.negative))
    func leavesCurrentFilesAlone() throws {
        let folder = try TemporaryFolder()
        let store = try store(folder)
        try store.save(settings(.about), to: .settings, version: 1)
        let before = inode(folder)
        _ = SettingsFile(store: store)
        #expect(inode(folder) == before)
    }

    @Test("a file a newer build wrote is not written again at launch, and a change keeps its fields", .tags(.negative))
    func keepsNewerFields() throws {
        let folder = try TemporaryFolder()
        let store = try store(folder)
        // A newer build writes every field this one knows, and one it does not: `hotkeys`.
        try folder.write(
            #"""
            {"schemaVersion": 1, "hotkeys": {"toggle": "ctrl-opt-h"}, "settingsWindow": {"section": "about"},
             "welcome": {"done": true, "step": "about"},
             "permissions": {"accessibility": {"asked": false, "seenGranted": false},
                             "screen-recording": {"asked": false, "seenGranted": false},
                             "location": {"asked": false, "seenGranted": false},
                             "bluetooth": {"asked": false, "seenGranted": false}},
             "menuBar": {"iconStyle": "nookbar", "dividerLines": false, "autoCollapse": true, "autoCollapseDelay": 5,
                         "zonesAtQuit": {"hidden": true, "alwaysHidden": true}, "newItemZone": "hidden",
                         "revealOnHover": false, "revealOnClick": false, "revealOnScroll": false, "hoverDelay": 300,
                         "iconHidden": false, "moveFromNotch": false, "showsHiddenWithRoom": true,
                         "displays": [], "dividerGap": "blank"},
             "secondaryBar": {"itemPictures": false},
             "shortcuts": {"toggleHidden": null, "toggleAlwaysHidden": null, "secondaryBar": null,
                           "quickSearch": {"keyCode": 49, "modifiers": ["shift", "command"]}, "hideIcon": null,
                           "focusMode": null, "navigate": null, "items": [], "profiles": []},
             "profiles": {},
             "appearance": {"style": {"fill": {"kind": "none"}, "cornerRadius": 0, "borderWidth": 0,
                                      "borderColor": {"red": 1, "green": 1, "blue": 1, "alpha": 0.25},
                                      "shadow": false},
                            "perDisplay": false, "displays": [], "pills": false, "measureMenuBar": false},
             "rules": {"checkIconChanges": false},
             "layoutUnsettled": false}
            """#,
            to: "settings.json")
        let before = inode(folder)
        let file = SettingsFile(store: store)
        #expect(inode(folder) == before)
        var changed = file.settings
        changed.settingsWindow.section = .general
        file.update(changed)
        file.flush()
        let saved = folder.text("settings.json") ?? ""
        #expect(saved.contains(#""toggle" : "ctrl-opt-h""#))
        #expect(saved.contains(#""section" : "general""#))
    }
}
