import Foundation
import NookBarCore
import os

/// Furl's folder in Application Support: `~/Library/Application Support/com.lucasvu-labs.nookbar`.
public enum FurlDataFolder {
    public static var standard: URL {
        URL.applicationSupportDirectory.appending(path: "com.lucasvu-labs.nookbar", directoryHint: .isDirectory)
    }
}

/// One value kept as a JSON file, written atomically so a crash never leaves half a file. Reads and writes are
/// serialized, so the stores below can be shared between tasks.
final class JSONFile<Value: Codable & Sendable>: Sendable {
    let url: URL
    private let lock = OSAllocatedUnfairLock()

    init(url: URL) {
        self.url = url
    }

    /// The stored value, or `nil` when there is none. A file that cannot be read is moved aside under a dated name
    /// first, so the next save never overwrites what the user had.
    func read() -> Value? {
        lock.withLockUnchecked {
            guard let data = try? Data(contentsOf: url) else { return nil }
            do {
                return try JSONFile.decoder.decode(Value.self, from: data)
            } catch {
                let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
                let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
                try? FileManager.default.moveItem(at: url, to: aside)
                Logger(subsystem: "com.lucasvu-labs.nookbar", category: "storage").error(
                    "\(self.url.lastPathComponent, privacy: .public) could not be read and was kept as \(aside.lastPathComponent, privacy: .public)"
                )
                return nil
            }
        }
    }

    func write(_ value: Value) throws {
        try lock.withLockUnchecked { try store(value) }
    }

    /// Reads, changes and writes back under one lock.
    func update(_ change: (inout Value) -> Void, default initial: Value) throws {
        try lock.withLockUnchecked {
            var value =
                (try? Data(contentsOf: url)).flatMap { try? JSONFile.decoder.decode(Value.self, from: $0) } ?? initial
            change(&value)
            try store(value)
        }
    }

    func delete() throws {
        try lock.withLockUnchecked {
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
            try FileManager.default.removeItem(at: url)
        }
    }

    private func store(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONFile.encoder.encode(value).write(to: url, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Everything Furl keeps, one JSON file per kind. A missing or unreadable file gives the defaults, so a bad
/// edit by hand never stops Furl from starting; an unreadable one is kept beside it.
public struct FurlFileStore: FurlStoring {
    /// The rule log keeps the newest entries only.
    static let ruleLogLimit = 200

    private let settings: JSONFile<FurlSettings>
    private let profiles: JSONFile<[Profile]>
    private let rules: JSONFile<[Rule]>
    private let layout: JSONFile<BarLayout>
    private let log: JSONFile<[RuleLogEntry]>

    public init(folder: URL = FurlDataFolder.standard) {
        settings = JSONFile(url: folder.appending(path: "settings.json"))
        profiles = JSONFile(url: folder.appending(path: "profiles.json"))
        rules = JSONFile(url: folder.appending(path: "rules.json"))
        layout = JSONFile(url: folder.appending(path: "layout.json"))
        log = JSONFile(url: folder.appending(path: "rule-log.json"))
    }

    public func loadSettings() -> FurlSettings { settings.read() ?? FurlSettings() }
    public func saveSettings(_ value: FurlSettings) throws { try settings.write(value) }
    public func loadProfiles() -> [Profile] { profiles.read() ?? [] }
    public func saveProfiles(_ value: [Profile]) throws { try profiles.write(value) }
    public func loadRules() -> [Rule] { rules.read() ?? [] }
    public func saveRules(_ value: [Rule]) throws { try rules.write(value) }
    public func loadLayout() -> BarLayout { layout.read() ?? BarLayout() }
    public func saveLayout(_ value: BarLayout) throws { try layout.write(value) }
    public func ruleLog() -> [RuleLogEntry] { log.read() ?? [] }

    /// Newest first, capped.
    public func appendRuleLog(_ entry: RuleLogEntry) throws {
        try log.update(
            { entries in
                entries.insert(entry, at: 0)
                if entries.count > Self.ruleLogLimit { entries.removeLast(entries.count - Self.ruleLogLimit) }
            }, default: [])
    }

    public func clearRuleLog() throws { try log.delete() }
}

/// `session.lock` exists while Furl runs. Finding it at launch means the last session ended without quitting,
/// so Furl starts with every zone shown and nothing stays out of view (spec section 4.1).
public struct SessionMarker: SessionRecording {
    private let url: URL

    public init(folder: URL = FurlDataFolder.standard) {
        url = folder.appending(path: "session.lock")
    }

    public func begin() -> Bool {
        let path = url.path(percentEncoded: false)
        let crashed = FileManager.default.fileExists(atPath: path)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: Data("\(getpid())\n".utf8))
        return crashed
    }

    public func end() {
        try? FileManager.default.removeItem(at: url)
    }
}
