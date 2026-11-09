import Foundation
import NookBarCore
import NookBarPlatform
import Testing

/// The files Export… writes and Import… reads (PROF-04, R4 and INV4 of SPEC-FURL-2026-11-09-010): a file over the limit
/// is refused by its size before a byte of it is read, and a write replaces the file whole. Each test works in a folder
/// of its own under the temporary directory.
@Suite("Profile files")
struct ProfileFileAccessTests {
    private final class Folder {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "nookbar-profiles-\(UUID().uuidString)", directoryHint: .isDirectory)

        init() throws {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        func file(_ name: String) -> URL {
            url.appending(path: name)
        }

        deinit {
            try? FileManager.default.removeItem(at: url)
        }
    }

    @Test("a file within the limit reads whole")
    func readsWhole() throws {
        let folder = try Folder()
        let file = folder.file("NookBar Profiles.json")
        try Data("{\"format\": \"nookbar-profiles\"}".utf8).write(to: file)
        #expect(try ProfileFileAccess().read(file, limit: 1_048_576) == Data("{\"format\": \"nookbar-profiles\"}".utf8))
    }

    @Test("a file of 1 MB and 1 byte is refused as too large (R4.c)", .tags(.negative))
    func oneByteTooMany() throws {
        let folder = try Folder()
        let file = folder.file("big.json")
        try Data(repeating: 0x20, count: 1_048_577).write(to: file)
        #expect(throws: ProfileImportError.tooLarge) { try ProfileFileAccess().read(file, limit: 1_048_576) }
    }

    @Test("a sparse file of 4 GB is refused at once by its size, before any byte is read (R4.c)", .tags(.negative))
    func refusedBySize() throws {
        let folder = try Folder()
        let file = folder.file("huge.json")
        #expect(FileManager.default.createFile(atPath: file.path, contents: nil))
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 4 << 30)
        try handle.close()
        let start = ContinuousClock.now
        #expect(throws: ProfileImportError.tooLarge) { try ProfileFileAccess().read(file, limit: 1_048_576) }
        #expect(start.duration(to: .now) < .milliseconds(500))
    }

    @Test("a file that is not there is an error, not an empty file", .tags(.negative))
    func missingFile() throws {
        let folder = try Folder()
        #expect(throws: (any Error).self) { try ProfileFileAccess().read(folder.file("gone.json"), limit: 1_048_576) }
    }

    @Test("a write replaces the file whole")
    func writeReplaces() throws {
        let folder = try Folder()
        let file = folder.file("NookBar Profiles.json")
        let access = ProfileFileAccess()
        try access.write(Data(repeating: 0x41, count: 100), to: file)
        try access.write(Data("short".utf8), to: file)
        #expect(try Data(contentsOf: file) == Data("short".utf8))
    }
}
