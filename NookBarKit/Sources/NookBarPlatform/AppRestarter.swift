import AppKit
import NookBarCore
import os

/// Restarts NookBar for a new interface language (ADR-WS-2026-10-22-004): a small shell waits for this process to end,
/// for about 30 seconds at most, then opens the bundle again; NookBar then quits the normal way.
public struct AppRestarter: AppRestarting {
    public let bundleURL: URL
    public let processIdentifier: Int32

    public init(bundleURL: URL = Bundle.main.bundleURL, processIdentifier: Int32 = getpid()) {
        self.bundleURL = bundleURL
        self.processIdentifier = processIdentifier
    }

    /// The shell and its arguments. `open -n` starts a new copy even while Launch Services still lists the old one.
    public nonisolated static func command(waitingFor processIdentifier: Int32, thenOpen bundleURL: URL) -> (
        executable: URL, arguments: [String]
    ) {
        // 150 checks 0.2 s apart: about 30 seconds.
        let script = """
            i=0
            while kill -0 "$1" 2>/dev/null && [ "$i" -lt 150 ]; do sleep 0.2; i=$((i + 1)); done
            exec /usr/bin/open -n "$2"
            """
        return (
            URL(fileURLWithPath: "/bin/sh"),
            ["-c", script, "nookbar-restart", String(processIdentifier), bundleURL.path(percentEncoded: false)]
        )
    }

    public func restart() {
        let command = Self.command(waitingFor: processIdentifier, thenOpen: bundleURL)
        let process = Process()
        process.executableURL = command.executable
        process.arguments = command.arguments
        do {
            try process.run()
        } catch {
            NookBarLog.app.error("Could not start the restart helper: \(error.localizedDescription, privacy: .public)")
            return
        }
        NookBarLog.app.notice("Restarting for a new interface language")
        NSApplication.shared.terminate(nil)
    }
}
