import Darwin
import Foundation
import NookBarCore
import Synchronization

/// The kinds of data NookBar keeps, one JSON file each in its data folder (DATA-01).
public enum DataFile: String, CaseIterable, Sendable {
    case settings
    case profiles
    case rules
    case layout
    case ruleLog = "rule-log"

    public var fileName: String { rawValue + ".json" }
}

/// What opening the data folder took, for the log: counts and kinds, never paths (DATA-04, DATA-05).
public struct PreparationReport: Equatable, Sendable {
    public var createdFolder = false
    /// The folder and files whose mode was looser than 0700 and 0600.
    public var repairedModes = 0
    /// Temporary files a save left when NookBar stopped in the middle of it.
    public var removedTemporaryFiles = 0
    /// Files without a `schemaVersion`, moved unread into `Draft-2026-11/`.
    public var movedToDraft: [DataFile] = []
    /// Kinds whose file could not be moved aside: NookBar does not save them this session, so as not to overwrite it.
    public var blocked: [DataFile] = []

    public init() {}
}

/// A file the store set aside because it could not read it, or a newer NookBar wrote it (DATA-03).
public struct SetAsideCopy: Equatable, Sendable {
    public let file: DataFile
    /// The copy's file name, such as `settings.unreadable-20261107-101500.json`.
    public let name: String

    public init(file: DataFile, name: String) {
        self.file = file
        self.name = name
    }
}

public enum LoadResult<Value> {
    case missing
    case loaded(Value)
    case setAside(SetAsideCopy)
    /// The kind's file could not be set aside; NookBar runs with defaults and saves nothing for it this session.
    case blocked
}

/// A save NookBar's own rules refuse. A system call that fails throws its `POSIXError` instead, whose domain and number
/// the log shows.
public enum StoreError: Error, Equatable {
    case blocked(DataFile)
    case notAnObject(DataFile)
}

/// NookBar's data files in the one folder it is given (DATA-01 to DATA-05, DATA-07). The folder has no default, so
/// tests and scripts always name theirs. Every file is a JSON object with an integer `schemaVersion`, written whole
/// through a temporary file and a rename, one save at a time, with mode 0600 in a folder with mode 0700.
public final class DataStore: Sendable {
    public static let draftFolderName = "Draft-2026-11"
    /// How many set-aside copies of each file the folder keeps.
    public static let keptCopies = 5

    public let folder: URL
    private let now: @Sendable () -> Date
    private let timeZone: TimeZone
    private let blockedFiles = Mutex<Set<DataFile>>([])

    public init(folder: URL, now: @escaping @Sendable () -> Date = Date.init, timeZone: TimeZone = .current) {
        self.folder = folder
        self.now = now
        self.timeZone = timeZone
    }

    /// Opens the folder at launch: creates it, repairs loose modes, removes temporary files a stopped save left, and
    /// moves the five data files that have no `schemaVersion` into `Draft-2026-11/` unread.
    public func prepare() throws -> PreparationReport {
        var report = PreparationReport()
        report.createdFolder = try makeFolder(folder)
        let draft = folder.appending(path: Self.draftFolderName, directoryHint: .isDirectory)
        for directory in [folder, draft] where isDirectory(directory) && repair(directory, to: 0o700) {
            report.repairedModes += 1
        }
        for name in try names(in: folder) {
            if isTemporary(name) {
                unlink(folder.appending(path: name).path)
                report.removedTemporaryFiles += 1
            } else if isOurs(name), repair(folder.appending(path: name), to: 0o600) {
                report.repairedModes += 1
            }
        }
        for name in (try? names(in: draft)) ?? [] where repair(draft.appending(path: name), to: 0o600) {
            report.repairedModes += 1
        }
        for file in DataFile.allCases {
            let url = folder.appending(path: file.fileName)
            guard let data = try? Data(contentsOf: url), Self.isJSON(data), Self.version(of: data) == nil else {
                continue
            }
            if moveToDraft(file) {
                report.movedToDraft.append(file)
            } else {
                block(file)
                report.blocked.append(file)
            }
        }
        return report
    }

    /// Reads `file`. One that does not decode, or holds a `schemaVersion` above `version`, is set aside.
    public func load<Value: Decodable>(_ file: DataFile, as type: Value.Type, version: Int) -> LoadResult<Value> {
        if isBlocked(file) {
            return .blocked
        }
        guard let data = try? Data(contentsOf: folder.appending(path: file.fileName)) else { return .missing }
        if Self.isJSON(data), Self.version(of: data) == nil {
            // Unversioned: the draft's, or written by hand since launch. It is never read as current data.
            return moveToDraft(file) ? .missing : blockAndReport(file)
        }
        if let stored = Self.version(of: data), stored <= version,
            let value = try? JSONDecoder().decode(type, from: data)
        {
            return .loaded(value)
        }
        guard let copy = setAside(file) else { return blockAndReport(file) }
        return .setAside(copy)
    }

    /// Writes `value` with `schemaVersion` `version` at the top level, whole, through a temporary file and a rename.
    public func save<Value: Encodable>(_ value: Value, to file: DataFile, version: Int) throws {
        guard !isBlocked(file) else { throw StoreError.blocked(file) }
        let data = try AtomicFile.encoder().encode(VersionedValue(version: version, value: value))
        guard (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
            throw StoreError.notAnObject(file)
        }
        try writing { _ = try makeFolder(folder) }
        try writing { try write(data, to: folder.appending(path: file.fileName)) }
    }

    /// Whether `file` holds exactly what saving `value` would write, compared as JSON; false when it cannot tell.
    public func holds<Value: Encodable>(_ value: Value, in file: DataFile, version: Int) -> Bool {
        guard let stored = try? Data(contentsOf: folder.appending(path: file.fileName)),
            let written = try? AtomicFile.encoder().encode(VersionedValue(version: version, value: value)),
            let storedObject = try? JSONSerialization.jsonObject(with: stored) as? NSDictionary,
            let writtenObject = try? JSONSerialization.jsonObject(with: written) as? NSDictionary
        else { return false }
        return storedObject == writtenObject
    }

    /// The set-aside copies in the folder, newest first.
    public func setAsideCopies() -> [SetAsideCopy] {
        let names = (try? names(in: folder)) ?? []
        return DataFile.allCases.flatMap { file in
            names.compactMap { name in
                Self.copyOrder(name, of: file).map { (order: $0, copy: SetAsideCopy(file: file, name: name)) }
            }
        }
        .sorted { $0.order > $1.order }
        .map(\.copy)
    }

    // MARK: Folder

    /// Creates `directory` with mode 0700 when it is missing; true when it did.
    private func makeFolder(_ directory: URL) throws -> Bool {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else { throw AtomicFile.failure(ENOTDIR) }
            return false
        }
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(directory.path, 0o700)
        return true
    }

    /// Sets the mode of `url` to `mode` when it grants the group or others anything; true when it did.
    private func repair(_ url: URL, to mode: mode_t) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & 0o077 != 0 else { return false }
        return chmod(url.path, mode) == 0
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func names(in directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path)
    }

    /// The data files, `session.lock` and set-aside copies: the only names in the folder the store looks after.
    private func isOurs(_ name: String) -> Bool {
        name == "session.lock"
            || DataFile.allCases.contains { $0.fileName == name || Self.copyOrder(name, of: $0) != nil }
    }

    private func isTemporary(_ name: String) -> Bool {
        DataFile.allCases.contains { name.hasPrefix(".\($0.fileName).tmp-") } || name.hasPrefix(".session.lock.tmp-")
    }

    // MARK: Moving aside

    /// Moves `file` into `Draft-2026-11/`, with `-2`, `-3` when its name is taken there; false when it could not.
    private func moveToDraft(_ file: DataFile) -> Bool {
        let draft = folder.appending(path: Self.draftFolderName, directoryHint: .isDirectory)
        guard (try? makeFolder(draft)) != nil else { return false }
        let source = folder.appending(path: file.fileName)
        for attempt in 1...100 {
            let name = attempt == 1 ? file.fileName : "\(file.rawValue)-\(attempt).json"
            if renamex_np(source.path, draft.appending(path: name).path, UInt32(RENAME_EXCL)) == 0 {
                chmod(draft.appending(path: name).path, 0o600)
                return true
            }
            guard errno == EEXIST else { return false }
        }
        return false
    }

    /// Renames `file` to `<name>.unreadable-<yyyyMMdd-HHmmss>.json`, with `-2`, `-3` when the name is taken, and keeps
    /// the `keptCopies` newest copies; nil when it could not.
    private func setAside(_ file: DataFile) -> SetAsideCopy? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now())
        let source = folder.appending(path: file.fileName)
        for attempt in 1...100 {
            let name = "\(file.rawValue).unreadable-\(stamp)" + (attempt == 1 ? "" : "-\(attempt)") + ".json"
            if renamex_np(source.path, folder.appending(path: name).path, UInt32(RENAME_EXCL)) == 0 {
                let older = setAsideCopies().filter { $0.file == file }.dropFirst(Self.keptCopies)
                for copy in older {
                    unlink(folder.appending(path: copy.name).path)
                }
                return SetAsideCopy(file: file, name: name)
            }
            guard errno == EEXIST else { return nil }
        }
        return nil
    }

    /// Where `name` stands among `file`'s set-aside copies, larger being newer; nil when it is not one.
    private static func copyOrder(_ name: String, of file: DataFile) -> String? {
        let prefix = "\(file.rawValue).unreadable-"
        guard name.hasPrefix(prefix), name.hasSuffix(".json") else { return nil }
        let middle = name.dropFirst(prefix.count).dropLast(".json".count)
        let parts = middle.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, parts[0].count == 8, parts[1].count == 6,
            parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) })
        else { return nil }
        let suffix = parts.count == 3 ? Int(parts[2]) ?? 1 : 1
        return "\(parts[0])\(parts[1])" + String(format: "%06d", suffix)
    }

    private func block(_ file: DataFile) {
        blockedFiles.withLock { _ = $0.insert(file) }
    }

    private func isBlocked(_ file: DataFile) -> Bool {
        blockedFiles.withLock { $0.contains(file) }
    }

    private func blockAndReport<Value>(_ file: DataFile) -> LoadResult<Value> {
        block(file)
        return .blocked
    }

    // MARK: Writing

    private static let writeLock = Mutex(())

    /// Runs `body` while no other save of this process writes.
    private func writing<T>(_ body: () throws -> T) throws -> T {
        try Self.writeLock.withLock { _ in try body() }
    }

    private func write(_ data: Data, to url: URL) throws {
        try AtomicFile.write(data, to: url)
    }

    // MARK: JSON

    private static func isJSON(_ data: Data) -> Bool {
        (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil
    }

    /// The integer `schemaVersion` at the top level of a JSON object, the only key the store reads before it knows the
    /// file is current; nil when there is none.
    private static func version(of data: Data) -> Int? {
        try? JSONDecoder().decode(VersionProbe.self, from: data).schemaVersion
    }

    private struct VersionProbe: Decodable {
        let schemaVersion: Int
    }
}
