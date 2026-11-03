import AppKit
import NookBarCore

/// The language macOS keeps for one app, the one System Settings › General › Language & Region › Applications
/// sets: `AppleLanguages` in the app's own preferences, read when the app starts (ADR-WS-2026-10-22-004).
public struct AppLanguagePreference: InterfaceLanguageStoring {
    static let key = "AppleLanguages"
    public let available: [String]
    public let systemLanguage: String?
    /// The preferences domain: the app's bundle identifier, or the suite a test uses.
    private let domain: String
    private let suite: String?

    public init(bundle: Bundle = .main) {
        let available = InterfaceLanguages.shipped(
            localizations: bundle.localizations, development: bundle.developmentLocalization)
        self.available = available
        // The languages set for the whole Mac; the app's own list would include its choice and launch arguments.
        let languages = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[Self.key]
        systemLanguage = InterfaceLanguages.match(languages as? [String] ?? [], in: available)
        domain = bundle.bundleIdentifier ?? ""
        suite = nil
    }

    /// Tests keep the choice in a suite of their own.
    init(suite: String, available: [String], systemLanguage: String? = nil) {
        self.available = available
        self.systemLanguage = systemLanguage
        domain = suite
        self.suite = suite
    }

    /// Looked up on every call: UserDefaults is not Sendable.
    private var defaults: UserDefaults {
        suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }

    public func chosen() -> String? {
        // Only the app's own domain: the merged value also holds the languages of macOS and those of a
        // `-AppleLanguages` launch argument.
        let stored = defaults.persistentDomain(forName: domain)?[Self.key] as? [String] ?? []
        return InterfaceLanguages.match(stored, in: available)
    }

    public func choose(_ language: String?) {
        if let language {
            defaults.set([language], forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}

/// Opens the app again once it has quit: a shell waits for this process to end, then opens the app bundle as a new
/// copy. Opening it before quitting would leave two copies owning the menu bar for a moment.
public struct AppRelauncher: AppRelaunching {
    private let command: [String]
    private let processID: Int32

    /// `open -n`: for a moment after the process ends, Launch Services still counts the app as running, and a plain
    /// `open` would only bring that ended copy to the front.
    public init(bundle: URL = Bundle.main.bundleURL) {
        self.init(
            command: ["/usr/bin/open", "-n", bundle.path(percentEncoded: false)],
            processID: ProcessInfo.processInfo.processIdentifier)
    }

    /// Tests wait for another process and run another command than `open`.
    init(command: [String], processID: Int32) {
        self.command = command
        self.processID = processID
    }

    @MainActor public func relaunch() throws {
        try openAfterExit()
        NSApp.terminate(nil)
    }

    /// Starts the shell. Foundation gives it a process group of its own, and launchd abandons an app's process
    /// group when the app ends, so the shell outlives the app.
    func openAfterExit() throws {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        // The process ID and the command are arguments, never part of the script, so no path can change what runs.
        shell.arguments = ["-c", Self.script, "relaunch", String(processID)] + command
        shell.standardInput = FileHandle.nullDevice
        shell.standardOutput = FileHandle.nullDevice
        shell.standardError = FileHandle.nullDevice
        try shell.run()
    }

    /// Waits while process $1 runs, checking every 0.2 seconds for 30 seconds at most, then runs the remaining
    /// arguments as a command.
    static let script = """
        pid=$1
        shift
        checks=0
        while kill -0 "$pid" 2>/dev/null; do
            checks=$((checks + 1))
            if [ "$checks" -gt 150 ]; then exit 1; fi
            sleep 0.2
        done
        exec "$@"
        """
}
