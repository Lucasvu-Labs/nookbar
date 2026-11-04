import AppKit
import NookBarCore
import NookBarPlatform
import NookBarUI
import os

/// The composition root: the only place that wires NookBarPlatform's adapters into NookBarUI.
final class NookBarRuntime {
    private static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.lucasvu-labs.nookbar"

    /// Debug builds started with `-NookBarSecondCopy YES` (`make run-fresh SECOND=1`), for `make snapshots` or for
    /// `make probes` skip the check; Release builds never read these arguments (ADR-WS-2026-10-23-001).
    static func handOverIfAnotherCopyRuns() {
        #if DEBUG
            if UserDefaults.standard.bool(forKey: "NookBarSecondCopy") || NookBarSnapshots.folder != nil
                || NookBarProbes.isRequested
            {
                return
            }
        #endif
        SingleCopyLaunch.handOverIfAnotherCopyRuns(bundleIdentifier: bundleIdentifier)
    }

    private let settings: SettingsWindowController
    private let statusItem: StatusItemController
    private let scanner = ScannerClient()
    private var reopenRequests: ReopenRequests?
    private var termination: TerminationSignal?

    init() {
        let language = LanguageModel(
            store: DefaultsLanguageStore(defaults: .standard, domain: Self.bundleIdentifier),
            restarter: AppRestarter(),
            shipped: Bundle.main.localizations.filter { $0 != "Base" }
        )
        let settings = SettingsWindowController(language: language)
        self.settings = settings
        NSApplication.shared.mainMenu = MainMenu.make { settings.show() }
        statusItem = StatusItemController(
            image: NSImage(named: "MenuBarIcon"),
            openSettings: { settings.show() },
            quit: { NSApplication.shared.terminate(nil) }
        )
        NookBarLog.app.notice("Added the status item")
        reopenRequests = ReopenRequests(bundleIdentifier: Self.bundleIdentifier) {
            NookBarLog.app.notice("Another copy asked for Settings; opened Settings")
            settings.show()
        }
        termination = TerminationSignal {
            NookBarLog.app.notice("Received SIGTERM; quitting")
            NSApplication.shared.terminate(nil)
        }
        Task { await logScannerVersion() }
        #if DEBUG
            // `make smoke`: Restart Now, as Settings › General › Language offers it, once launching has finished.
            if UserDefaults.standard.bool(forKey: "NookBarRestartAfterLaunch") {
                Task { language.restartNow() }
            }
        #endif
    }

    func openSettings() {
        settings.show()
    }

    func stop() {
        statusItem.remove()
        NookBarLog.app.notice("Removed the status item; quitting")
    }

    private func logScannerVersion() async {
        do {
            let version = try await scanner.version()
            NookBarLog.scanner.notice("NookBarScanner \(version, privacy: .public) answered")
        } catch {
            NookBarLog.scanner.error("NookBarScanner did not answer: \(String(describing: error), privacy: .public)")
        }
    }
}
