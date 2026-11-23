import Darwin
import Foundation
import NookBarCore
import NookBarStorage
import Testing

/// `profiles.json`: the saved layout, written at once when it changes and read back at the next launch (R3, D1).
@MainActor
@Suite("Profiles file")
struct ProfilesFileTests {
    private func store(_ folder: borrowing TemporaryFolder) throws -> DataStore {
        let store = DataStore(folder: folder.data)
        _ = try store.prepare()
        return store
    }

    private func layout() -> ProfileSet {
        ProfileSet.recording(
            Arrangement(
                visible: [unwrapped(ItemKey(text: "com.example.a"))],
                hidden: [unwrapped(ItemKey(text: "com.example.h"))]),
            into: nil, newID: unwrapped(UUID(uuidString: "00000000-0000-0000-0000-000000000001")))
    }

    private func mode(_ folder: borrowing TemporaryFolder, _ name: String) -> mode_t? {
        var info = stat()
        return stat(folder.url(name).path, &info) == 0 ? info.st_mode & 0o777 : nil
    }

    @Test("with no profiles.json nothing is saved yet; a save writes it at once, 0600, and the next launch reads it")
    func saveAndReadBack() throws {
        let folder = try TemporaryFolder()
        let file = ProfilesFile(store: try store(folder))
        #expect(file.profiles == nil)
        file.save(layout())
        #expect(file.profiles == layout())
        #expect(mode(folder, "profiles.json") == 0o600)
        let text = folder.text("profiles.json") ?? ""
        #expect(text.contains("\"schemaVersion\" : 1"))
        #expect(text.contains("\"name\" : \"Everyday\""))
        #expect(ProfilesFile(store: try store(folder)).profiles == layout())
    }

    @Test("saving what the file already holds writes nothing", .tags(.negative))
    func unchangedWritesNothing() throws {
        let folder = try TemporaryFolder()
        let file = ProfilesFile(store: try store(folder))
        file.save(layout())
        try FileManager.default.removeItem(at: folder.url("profiles.json"))
        file.save(layout())
        #expect(folder.text("profiles.json") == nil)
    }

    @Test("an unreadable profiles.json is set aside, and NookBar runs as if nothing were saved", .tags(.negative))
    func unreadableIsSetAside() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write(#"{"schemaVersion": 1, "profiles": [{"id": "not a uuid"}]}"#, to: "profiles.json")
        let file = ProfilesFile(store: try store(folder))
        #expect(file.profiles == nil)
        let copy = try #require(file.setAside)
        #expect(copy.file == .profiles)
        #expect(copy.name.hasPrefix("profiles.unreadable-"))
        #expect(folder.text("profiles.json") == nil)
        // No profile's shortcut may be dropped for a file NookBar could not read (R8.e of slice 8).
        #expect(!file.wasRead)
    }

    @Test("slice 8's profiles, with symbols, locks and Focus Mode lists, are written and read back (R1)")
    func sliceEightProfiles() throws {
        let folder = try TemporaryFolder()
        let file = ProfilesFile(store: try store(folder))
        #expect(file.wasRead)
        let work = Profile(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Work", symbol: "briefcase",
            locked: true, focusAllowlist: [ItemKey(text: "com.example.a")!],
            arrangement: Arrangement(visible: [ItemKey(text: "com.example.a")!]))
        var set = layout()
        set.profiles.append(work)
        set.activeProfile = work.id
        file.save(set)
        let text = folder.text("profiles.json") ?? ""
        #expect(text.contains("\"symbol\" : \"briefcase\""))
        #expect(text.contains("\"locked\" : true"))
        let again = ProfilesFile(store: try store(folder))
        #expect(again.profiles == set)
        #expect(again.wasRead)
    }
}
