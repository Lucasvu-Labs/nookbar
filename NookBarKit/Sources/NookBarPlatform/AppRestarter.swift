import AppKit
import NookBarCore
import os

/// Restarts NookBar for a new interface language (ADR-WS-2026-10-22-004): a small shell waits for this process to end,
/// for about 30 seconds at most, then opens the bundle again; NookBar then quits the normal way.
public struct AppRestarter: AppRestarting {
    public let bundleURL: URL
    public let processIdentifier: Int32
    /// Launch arguments the new copy gets, such as the data folder a Debug build was given.
    public let arguments: [String]

    public init(bundleURL: URL = Bundle.main.bundleURL, processIdentifier: Int32 = getpid(), arguments: [String] = []) {
        self.bundleURL = bundleURL
        self.processIdentifier = processIdentifier
        self.arguments = arguments
    }

    /// The shell and its arguments. `open -n` starts a new copy even while Launch Services still lists the old one.
    public nonisolated static func command(
        waitingFor processIdentifier: Int32,
        thenOpen bundleURL: URL,
        passing arguments: [String] = []
    ) -> (executable: URL, arguments: [String]) {
        // 150 checks 0.2 s apart: about 30 seconds. The arguments after the bundle reach the new copy as they are,
        // as positional parameters, never as part of the script.
        let script = """
            pid="$1"
            bundle="$2"
            shift 2
            i=0
            while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 150 ]; do sleep 0.2; i=$((i + 1)); done
            if [ "$#" -gt 0 ]; then exec /usr/bin/open -n "$bundle" --args "$@"; fi
            exec /usr/bin/open -n "$bundle"
            """
        return (
            URL(fileURLWithPath: "/bin/sh"),
            ["-c", script, "nookbar-restart", String(processIdentifier), bundleURL.path(percentEncoded: false)]
                + arguments
        )
    }

    public func restart() {
        let command = Self.command(waitingFor: processIdentifier, thenOpen: bundleURL, passing: arguments)
        let process = Process()
        process.executableURL = command.executable
        process.arguments = command.arguments
        do {
            try process.run()
        } catch {
            NookBarLog.app.error("Could not start the restart helper: \(NookBarLog.describe(error), privacy: .public)")
            return
        }
        NookBarLog.app.notice("Restarting for a new interface language")
        NSApplication.shared.terminate(nil)
    }
}
