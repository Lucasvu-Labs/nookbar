import Darwin
import Foundation
import NookBarCore
import Synchronization

/// `session.lock` in the data folder (DATA-06): written after the single-copy check, removed when NookBar quits, and
/// found at the next launch when the session ended any other way.
public final class SessionMarker: Sendable {
    public static let fileName = "session.lock"

    public let folder: URL
    /// Whether this session wrote the marker, and so may remove it.
    private let owned = Mutex(false)

    public init(folder: URL) {
        self.folder = folder
    }

    /// Judges the marker the last session left, then writes this session's, unless a copy that still runs owns it.
    public func begin(_ record: SessionRecord, startTime: (Int32) -> Date?) throws -> PreviousSession {
        let url = folder.appending(path: Self.fileName)
        let data = try? Data(contentsOf: url)
        let previous = PreviousSession.judge(
            found: data != nil || FileManager.default.fileExists(atPath: url.path),
            record: data.flatMap { try? JSONDecoder().decode(SessionRecord.self, from: $0) },
            startTime: startTime
        )
        guard previous != .ownedByAnotherCopy else { return previous }
        let encoded = try AtomicFile.encoder().encode(
            VersionedValue(version: SessionRecord.schemaVersion, value: record))
        try AtomicFile.write(encoded, to: url)
        owned.withLock { $0 = true }
        return previous
    }

    /// Removes the marker when this session wrote it.
    public func end() {
        let wrote = owned.withLock { owned in
            let wrote = owned
            owned = false
            return wrote
        }
        if wrote {
            unlink(folder.appending(path: Self.fileName).path)
        }
    }
}
