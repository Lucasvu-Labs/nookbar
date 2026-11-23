import Darwin
import Foundation
import NookBarCore
import NookBarStorage
import Testing

/// `layout.json`: the user's spacers, groups and widgets, written at once when they change and read back at the next
/// launch (R5, R6, R10, D2).
@MainActor
@Suite("Own items file")
struct OwnItemsFileTests {
    private let id = unwrapped(UUID(uuidString: "00000000-0000-0000-0000-000000000006"))

    private func store(_ folder: borrowing TemporaryFolder) throws -> DataStore {
        let store = DataStore(folder: folder.data)
        _ = try store.prepare()
        return store
    }

    private func items() -> OwnItems {
        OwnItems(
            spacers: [Spacer(id: id, width: 24)],
            groups: [
                ItemGroup(
                    id: id, name: "Work",
                    members: [GroupMember(key: unwrapped(ItemKey(text: "com.example.a")), previousZone: .visible)])
            ],
            widgets: [Widget(id: id, symbol: "bolt", badge: "Go", action: .secondaryBar)])
    }

    private func mode(_ folder: borrowing TemporaryFolder, _ name: String) -> mode_t? {
        var info = stat()
        return stat(folder.url(name).path, &info) == 0 ? info.st_mode & 0o777 : nil
    }

    @Test("with no layout.json there are no items; a save writes it at once, 0600, and the next launch reads it (R5.a)")
    func saveAndReadBack() throws {
        let folder = try TemporaryFolder()
        let file = OwnItemsFile(store: try store(folder))
        #expect(file.items == OwnItems())
        file.save(items())
        #expect(file.items == items())
        #expect(mode(folder, "layout.json") == 0o600)
        let text = folder.text("layout.json") ?? ""
        #expect(text.contains("\"schemaVersion\" : 1"))
        #expect(text.contains("\"width\" : 24"))
        #expect(text.contains("\"previousZone\" : \"visible\""))
        #expect(text.contains("\"action\" : \"secondary-bar\""))
        #expect(OwnItemsFile(store: try store(folder)).items == items())
    }

    @Test("saving what the file already holds writes nothing", .tags(.negative))
    func unchangedWritesNothing() throws {
        let folder = try TemporaryFolder()
        let file = OwnItemsFile(store: try store(folder))
        file.save(items())
        try FileManager.default.removeItem(at: folder.url("layout.json"))
        file.save(items())
        #expect(folder.text("layout.json") == nil)
        file.save(OwnItems())
        #expect(folder.text("layout.json") != nil)
    }

    @Test("an unreadable layout.json is set aside, and NookBar runs with no items", .tags(.negative))
    func unreadableIsSetAside() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write(#"{"schemaVersion": 1, "spacers": 5"#, to: "layout.json")
        let file = OwnItemsFile(store: try store(folder))
        #expect(file.items == OwnItems())
        let copy = try #require(file.setAside)
        #expect(copy.file == .layout)
        #expect(copy.name.hasPrefix("layout.unreadable-"))
        #expect(folder.text("layout.json") == nil)
    }

    @Test("a hand-edited width rounds and clamps into 8...80 pt (BAR-05)", .tags(.negative))
    func handEditedWidth() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write(
            #"{"schemaVersion": 1, "spacers": [{"id": "00000000-0000-0000-0000-000000000006", "width": 20.4}, {"id": "00000000-0000-0000-0000-000000000007", "width": 200}, {"id": "00000000-0000-0000-0000-000000000008", "width": 2}]}"#,
            to: "layout.json")
        #expect(OwnItemsFile(store: try store(folder)).items.spacers.map(\.width) == [20, 80, 8])
    }
}
