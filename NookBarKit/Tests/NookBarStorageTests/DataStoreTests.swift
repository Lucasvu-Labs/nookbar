import Darwin
import Foundation
import NookBarCore
import NookBarStorage
import Testing

/// A data folder of the test's own under the temporary directory, removed afterwards: never NookBar's real one.
struct TemporaryFolder: ~Copyable {
    let root: URL
    /// The data folder inside `root`, which does not exist until a test or the store creates it.
    let data: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "nookbar-tests-\(UUID().uuidString)")
        data = root.appending(path: "data", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func url(_ name: String) -> URL {
        data.appending(path: name)
    }

    func makeData(mode: Int = 0o700) throws {
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        chmod(data.path, mode_t(mode))
    }

    func write(_ text: String, to name: String, mode: Int = 0o600) throws {
        try Data(text.utf8).write(to: url(name))
        chmod(url(name).path, mode_t(mode))
    }

    func text(_ name: String) -> String? {
        (try? Data(contentsOf: url(name))).map { String(decoding: $0, as: UTF8.self) }
    }

    func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: data.path)) ?? []).sorted()
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }
}

/// The permission bits of the file or folder at `url`, or -1.
func mode(_ url: URL) -> Int {
    var info = stat()
    guard stat(url.path, &info) == 0 else { return -1 }
    return Int(info.st_mode & 0o777)
}

@Suite("Data store")
struct DataStoreTests {
    /// 2026-11-07 10:15:00 UTC.
    private static let moment = Date(timeIntervalSince1970: 1_794_046_500)

    private func store(_ folder: borrowing TemporaryFolder) -> DataStore {
        DataStore(folder: folder.data, now: { Self.moment }, timeZone: unwrapped(TimeZone(identifier: "UTC")))
    }

    @Test("a first save makes a 0700 folder and a 0600 settings.json with schemaVersion 1 and every field")
    func firstSave() throws {
        let folder = try TemporaryFolder()
        let store = store(folder)
        let report = try store.prepare()
        #expect(report.createdFolder)
        try store.save(NookBarSettings.defaults, to: .settings, version: NookBarSettings.schemaVersion)
        let json = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: folder.url("settings.json"))) as? [String: Any])
        #expect(json["schemaVersion"] as? Int == 1)
        #expect((json["settingsWindow"] as? [String: Any])?["section"] as? String == "general")
        #expect(mode(folder.data) == 0o700)
        #expect(mode(folder.url("settings.json")) == 0o600)
        #expect(folder.names() == ["settings.json"])
    }

    @Test("an unreadable file is set aside, the oldest of six copies goes, and readable files stay", .tags(.negative))
    func unreadableFile() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write(#"{"schemaVersion": 1, "settingsWin"#, to: "settings.json")
        for day in 1...5 {
            try folder.write("old", to: "settings.unreadable-2026110\(day)-090000.json")
        }
        try folder.write(#"{"schemaVersion": 1, "profiles": []}"#, to: "profiles.json")
        let store = store(folder)
        _ = try store.prepare()
        let result = store.load(.settings, as: NookBarSettings.self, version: 1)
        guard case .setAside(let copy) = result else {
            Issue.record("expected the file to be set aside, got \(result)")
            return
        }
        #expect(copy == SetAsideCopy(file: .settings, name: "settings.unreadable-20261107-101500.json"))
        #expect(folder.text(copy.name) == #"{"schemaVersion": 1, "settingsWin"#)
        #expect(folder.text("settings.unreadable-20261101-090000.json") == nil)
        #expect(store.setAsideCopies().count == 5)
        #expect(store.setAsideCopies().first == copy)
        #expect(folder.text("profiles.json") == #"{"schemaVersion": 1, "profiles": []}"#)
        #expect(!folder.names().contains("settings.json"))
    }

    @Test("a name already taken gets -2, never overwriting a copy", .tags(.negative))
    func copyNameTaken() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write("first", to: "settings.unreadable-20261107-101500.json")
        try folder.write("{", to: "settings.json")
        let store = store(folder)
        _ = try store.prepare()
        guard case .setAside(let copy) = store.load(.settings, as: NookBarSettings.self, version: 1) else {
            Issue.record("expected the file to be set aside")
            return
        }
        #expect(copy.name == "settings.unreadable-20261107-101500-2.json")
        #expect(folder.text("settings.unreadable-20261107-101500.json") == "first")
        #expect(store.setAsideCopies().first == copy)
    }

    @Test("the draft's files without schemaVersion move unread into Draft-2026-11", .tags(.negative))
    func draftFiles() throws {
        let folder = try TemporaryFolder()
        try folder.makeData(mode: 0o755)
        let draftSettings = #"{"hideDelay": 5, "language": "vi"}"#
        let draftProfiles = #"[{"name": "Everyday"}]"#
        try folder.write(draftSettings, to: "settings.json", mode: 0o644)
        try folder.write(draftProfiles, to: "profiles.json", mode: 0o644)
        let store = store(folder)
        let report = try store.prepare()
        #expect(report.movedToDraft == [.settings, .profiles])
        #expect(folder.text("Draft-2026-11/settings.json") == draftSettings)
        #expect(folder.text("Draft-2026-11/profiles.json") == draftProfiles)
        #expect(mode(folder.data) == 0o700)
        #expect(mode(folder.url("Draft-2026-11")) == 0o700)
        #expect(mode(folder.url("Draft-2026-11/settings.json")) == 0o600)
        guard case .missing = store.load(.settings, as: NookBarSettings.self, version: 1) else {
            Issue.record("the draft's settings must not be read")
            return
        }
        #expect(folder.names() == ["Draft-2026-11"])
    }

    @Test("a draft file whose name Draft-2026-11 already holds is kept as -2", .tags(.negative))
    func draftNameTaken() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try FileManager.default.createDirectory(at: folder.url("Draft-2026-11"), withIntermediateDirectories: true)
        try folder.write("[1]", to: "Draft-2026-11/settings.json")
        try folder.write("[2]", to: "settings.json")
        let report = try store(folder).prepare()
        #expect(report.movedToDraft == [.settings])
        #expect(folder.text("Draft-2026-11/settings.json") == "[1]")
        #expect(folder.text("Draft-2026-11/settings-2.json") == "[2]")
    }

    @Test("a file with a newer schemaVersion is set aside, not read with defaults and overwritten", .tags(.negative))
    func newerVersion() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        let newer = #"{"schemaVersion": 2, "settingsWindow": {"section": "about"}}"#
        try folder.write(newer, to: "settings.json")
        let store = store(folder)
        _ = try store.prepare()
        guard case .setAside(let copy) = store.load(.settings, as: NookBarSettings.self, version: 1) else {
            Issue.record("expected the newer file to be set aside")
            return
        }
        try store.save(NookBarSettings.defaults, to: .settings, version: 1)
        #expect(folder.text(copy.name) == newer)
        #expect(folder.text("settings.json")?.contains(#""schemaVersion" : 1"#) == true)
    }

    @Test("a readable file loads, and loose modes are repaired at launch")
    func loadsAndRepairs() throws {
        let folder = try TemporaryFolder()
        try folder.makeData(mode: 0o755)
        try folder.write(
            #"{"schemaVersion": 1, "settingsWindow": {"section": "about"}}"#, to: "settings.json", mode: 0o644)
        let store = store(folder)
        let report = try store.prepare()
        #expect(report.repairedModes == 2)
        #expect(mode(folder.url("settings.json")) == 0o600)
        guard case .loaded(let settings) = store.load(.settings, as: NookBarSettings.self, version: 1) else {
            Issue.record("expected the settings to load")
            return
        }
        #expect(settings.settingsWindow.section == .about)
    }

    @Test("a save cut off before its rename leaves the old file whole, and the next launch removes the temporary file")
    func interruptedSave() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        let old = #"{"schemaVersion": 1, "settingsWindow": {"section": "about"}}"#
        try folder.write(old, to: "settings.json")
        try folder.write(#"{"schemaVersion": 1, "sett"#, to: ".settings.json.tmp-0B7E5E2C")
        let report = try store(folder).prepare()
        #expect(report.removedTemporaryFiles == 1)
        #expect(folder.names() == ["settings.json"])
        #expect(folder.text("settings.json") == old)
    }

    @Test("files that are not NookBar's data stay as they are", .tags(.negative))
    func otherFilesUntouched() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write("notes", to: "notes.txt", mode: 0o644)
        let store = store(folder)
        _ = try store.prepare()
        try store.save(NookBarSettings.defaults, to: .settings, version: 1)
        #expect(folder.text("notes.txt") == "notes")
        #expect(mode(folder.url("notes.txt")) == 0o644)
        #expect(folder.names() == ["notes.txt", "settings.json"])
    }

    @Test("when a file cannot be moved aside, its kind is not saved this session", .tags(.negative))
    func blockedKind() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write("draft", to: "Draft-2026-11")
        try folder.write("[1]", to: "settings.json")
        let store = store(folder)
        let report = try store.prepare()
        #expect(report.blocked == [.settings])
        #expect(throws: StoreError.blocked(.settings)) {
            try store.save(NookBarSettings.defaults, to: .settings, version: 1)
        }
        #expect(folder.text("settings.json") == "[1]")
    }

    @Test("a save the system refuses throws its POSIX error, so that the log names the cause", .tags(.negative))
    func systemErrors() throws {
        let folder = try TemporaryFolder()
        let store = store(folder)
        _ = try store.prepare()
        chmod(folder.data.path, 0o500)
        defer { chmod(folder.data.path, 0o700) }
        let error = #expect(throws: (any Error).self) {
            try store.save(NookBarSettings.defaults, to: .settings, version: 1)
        }
        .map { $0 as NSError }
        #expect(error?.domain == NSPOSIXErrorDomain)
        #expect(error?.code == Int(EACCES))
    }
}
