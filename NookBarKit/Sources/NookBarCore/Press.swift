import Foundation

/// The item NookBarScanner is asked to press (BAR-15; R1 of slice 14): its app, and what Accessibility reported for it in
/// the last reading, by which the scanner finds it again.
public struct PressTarget: Equatable, Sendable {
    public var bundleIdentifier: String
    public var identifier: String?
    public var title: String?
    public var description: String?

    public init(bundleIdentifier: String, identifier: String?, title: String?, description: String?) {
        self.bundleIdentifier = bundleIdentifier
        self.identifier = identifier
        self.title = title
        self.description = description
    }

    /// The item of `key` in `reading`, when the reading has it with its app's bundle identifier.
    public init?(key: ItemKey, in reading: MenuBarReading) {
        guard let index = reading.identities.firstIndex(of: .stable(key)) else { return nil }
        let item = reading.items[index].reading
        guard let bundle = item.bundleIdentifier, !bundle.isEmpty else { return nil }
        self.init(
            bundleIdentifier: bundle, identifier: item.identifier, title: item.title, description: item.description)
    }
}

/// What came of a press (R1): pressed, or why not.
public enum PressOutcome: Equatable, Sendable {
    case pressed
    /// No process, several processes, or no single element matched.
    case notFound
    case notTrusted
    /// AXPress or the answer took longer than its limit, or `kAXErrorCannotComplete`.
    case timedOut
    /// AXPress returned this AXError.
    case failed(Int32)

    public var logName: String {
        switch self {
        case .pressed: "pressed"
        case .notFound: "not-found"
        case .notTrusted: "not-trusted"
        case .timedOut: "timed-out"
        case .failed(let error): "failed \(error)"
        }
    }

    /// The log's line for a press of an item that had no room; no name.
    public var logLine: String {
        "Pressed an item that had no room: \(logName)"
    }
}
