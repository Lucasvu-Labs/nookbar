import Foundation
import Testing

/// The source checks read the repository wherever it is checked out, also through a symbolic link such as `/tmp`, where
/// the directory enumerator answers with the links resolved (SPEC-FURL-2026-11-13-004 R3).
@Suite("Source scan paths")
struct SourceScanTests {
    /// A repository with `NookBar/Sub/A.swift` and a link to it whose name is longer than the real one, in a folder of
    /// this test's own. The temporary folder is itself under a link (`/var` to `/private/var`), so the real path is
    /// taken from `realpath`.
    private static func repository() throws -> (real: URL, link: URL) {
        let made = FileManager.default.temporaryDirectory.appending(path: "SourceScanTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        let resolved = try #require(realpath(made.path, nil))
        defer { free(resolved) }
        let base = URL(fileURLWithPath: String(cString: resolved))
        let real = base.appending(path: "checkout")
        try FileManager.default.createDirectory(
            at: real.appending(path: "NookBar/Sub"), withIntermediateDirectories: true)
        try "let a = 1\n".write(to: real.appending(path: "NookBar/Sub/A.swift"), atomically: true, encoding: .utf8)
        let link = base.appending(path: "a-longer-link-name")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        return (real, link)
    }

    @Test("through a link, each file keeps its path from the repository (R3.a)")
    func throughALink() throws {
        let repository = try Self.repository()
        defer { try? FileManager.default.removeItem(at: repository.real.deletingLastPathComponent()) }
        let files = try SourceScan.files(in: repository.link, folders: ["NookBar"])
        #expect(files.map(\.path) == ["NookBar/Sub/A.swift"])
        #expect(files.map(\.text) == ["let a = 1\n"])
    }

    @Test("from the real path, the same paths (R3.b)", .tags(.negative))
    func fromTheRealPath() throws {
        let repository = try Self.repository()
        defer { try? FileManager.default.removeItem(at: repository.real.deletingLastPathComponent()) }
        #expect(try SourceScan.files(in: repository.real, folders: ["NookBar"]).map(\.path) == ["NookBar/Sub/A.swift"])
    }
}
