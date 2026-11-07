import AppKit
import NookBarCore
import OSLog

/// The general pasteboard, for Copy Diagnostics (DIAG-01).
@MainActor
public struct Pasteboard: TextCopying {
    public init() {}

    public func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

/// NookBar's data folder in Finder (DIAG-02). It prepares the folder through the store first, so that a missing
/// folder is created with mode 0700 before Finder opens it.
@MainActor
public final class FinderDataFolder: DataFolderShowing {
    private let folder: URL
    private let prepare: () throws -> Void
    private let setAsideCopies: () -> [String]
    private let openInFinder: (URL) -> Void
    private let revealInFinder: (URL) -> Void

    /// `openInFinder` and `revealInFinder` default to Finder; tests pass their own.
    public init(
        folder: URL,
        prepare: @escaping () throws -> Void,
        setAsideCopies: @escaping () -> [String],
        openInFinder: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
        revealInFinder: @escaping (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    ) {
        self.folder = folder
        self.prepare = prepare
        self.setAsideCopies = setAsideCopies
        self.openInFinder = openInFinder
        self.revealInFinder = revealInFinder
    }

    public func open() throws {
        try prepare()
        openInFinder(folder)
    }

    public var newestSetAside: String? {
        setAsideCopies().first
    }

    public func revealNewestSetAside() {
        guard let name = newestSetAside else { return }
        revealInFinder(folder.appending(path: name))
    }
}

/// NookBar's own log entries of the last hour (DIAG-06), read through `OSLogStore` for this process. Under Xcode
/// (`OS_ACTIVITY_DT_MODE`) the store hands back private values, so each line is rebuilt from its parts with the log's
/// own rule: a string shows only when logged public, a number unless logged private.
public struct LogExporter: LogExporting {
    /// A piece of a log line: the text before an argument, the argument's format, and its value.
    public struct Part: Equatable, Sendable {
        public var literal: String
        /// Such as `%{public}s`, `%s` or `%ld`; empty for the text after the last argument.
        public var placeholder: String
        public var value: Value?

        public init(literal: String, placeholder: String, value: Value?) {
            self.literal = literal
            self.placeholder = placeholder
            self.value = value
        }
    }

    public enum Value: Equatable, Sendable {
        case string(String)
        case integer(Int64)
        case unsigned(UInt64)
        case double(Double)
        case data
    }

    /// The line `parts` make, every value the log would redact shown as `<private>`.
    public static func render(_ parts: [Part]) -> String {
        parts.map { part in
            part.placeholder.isEmpty ? part.literal : part.literal + shown(part)
        }
        .joined()
    }

    /// A value as the log shows it: strings only when logged public, numbers unless logged private.
    private static func shown(_ part: Part) -> String {
        let flags =
            part.placeholder.firstMatch(of: /\{([^}]*)\}/).map {
                Set($0.output.1.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
            } ?? []
        let isPrivate = flags.contains("private")
        switch part.value {
        case .string(let text)?: return flags.contains("public") ? text : "<private>"
        case .integer(let number)? where !isPrivate:
            return flags.contains("bool") ? (number != 0 ? "true" : "false") : String(number)
        case .unsigned(let number)? where !isPrivate: return String(number)
        case .double(let number)? where !isPrivate: return String(number)
        default: return "<private>"
        }
    }

    private static func part(_ component: OSLogMessageComponent) -> Part {
        let value: Value? =
            switch component.argumentCategory {
            case .string: component.argumentStringValue.map(Value.string)
            case .int64: .integer(component.argumentInt64Value)
            case .uInt64: .unsigned(component.argumentUInt64Value)
            case .double: .double(component.argumentDoubleValue)
            case .data: .data
            default: nil
            }
        return Part(literal: component.formatSubstring, placeholder: component.placeholder, value: value)
    }

    private let subsystem: String

    public init(subsystem: String = NookBarLog.subsystem) {
        self.subsystem = subsystem
    }

    public func exportLastHour(to url: URL) throws -> Int {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let since = store.position(date: Date().addingTimeInterval(-3600))
        let entries = try store.getEntries(at: since).compactMap { $0 as? OSLogEntryLog }
            .filter { $0.subsystem == subsystem }
        let dates = ISO8601DateFormatter()
        dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let lines = entries.map { entry in
            let message = Self.render(entry.components.map(Self.part))
            return "\(dates.string(from: entry.date)) [\(entry.category)] \(Self.name(of: entry.level)): \(message)"
        }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic)
        return entries.count
    }

    private static func name(of level: OSLogEntryLog.Level) -> String {
        switch level {
        case .debug: "debug"
        case .info: "info"
        case .notice: "notice"
        case .error: "error"
        case .fault: "fault"
        default: "log"
        }
    }
}
