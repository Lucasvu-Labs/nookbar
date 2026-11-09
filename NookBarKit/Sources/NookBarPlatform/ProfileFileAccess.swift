import Foundation
import NookBarCore

/// The files the user picks for Export… and Import… of profiles (PROF-04, D4 of SPEC-FURL-2026-11-09-010), as
/// `LogExporter` writes the file Export Logs… names: a read checks the file's size first, so a file over the limit is
/// refused before a byte of it is read, and never takes more than `limit` and one bytes; a write replaces the file
/// whole, through a temporary file beside it.
public struct ProfileFileAccess: ProfileFileAccessing {
    public init() {}

    public func read(_ url: URL, limit: Int) throws -> Data {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= limit else { throw ProfileImportError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        // The file may have grown since its size was read.
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ProfileImportError.tooLarge }
        return data
    }

    public func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }
}
