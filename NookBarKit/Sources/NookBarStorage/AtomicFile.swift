import Darwin
import Foundation

/// Whole-file writes for the data folder (DATA-02, DATA-04).
enum AtomicFile {
    /// Writes `data` to a temporary file with mode 0600 in the same folder, flushes it, and renames it over `url`, so
    /// that the file is always either the old or the new one, whole, and never readable by others.
    static func write(_ data: Data, to url: URL) throws {
        let temporary = url.deletingLastPathComponent()
            .appending(path: ".\(url.lastPathComponent).tmp-\(UUID().uuidString.prefix(8))")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw failure(errno) }
        let written = data.withUnsafeBytes { buffer -> Bool in
            guard let base = buffer.baseAddress else { return fsync(descriptor) == 0 }
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(descriptor, base + offset, buffer.count - offset)
                guard count > 0 else { return false }
                offset += count
            }
            return fsync(descriptor) == 0
        }
        let code = errno
        close(descriptor)
        guard written else {
            unlink(temporary.path)
            throw failure(code)
        }
        guard rename(temporary.path, url.path) == 0 else {
            let code = errno
            unlink(temporary.path)
            throw failure(code)
        }
    }

    /// The system's error for `code`, an `errno` value: its domain and number are what the log shows (DIAG-03).
    static func failure(_ code: Int32) -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    /// The encoder every data file is written with: readable, stable key order, slashes as they are.
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

/// `value`'s keys with `schemaVersion` beside them in one JSON object.
struct VersionedValue<Value: Encodable>: Encodable {
    private enum VersionKey: String, CodingKey {
        case schemaVersion
    }

    let version: Int
    let value: Value

    func encode(to encoder: any Encoder) throws {
        try value.encode(to: encoder)
        var container = encoder.container(keyedBy: VersionKey.self)
        try container.encode(version, forKey: .schemaVersion)
    }
}
