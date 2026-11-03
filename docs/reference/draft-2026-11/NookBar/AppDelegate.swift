import AppKit
import NookBarCore
import NookBarUI

/// Entry point. Furl is an agent app: no Dock icon and no main window, only its status items.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        #if DEBUG
            // `make run-fresh SECOND=1` starts a second copy next to one that already runs.
            let allowsSecondCopy =
                UserDefaults.standard.bool(forKey: "NookBarSecondCopy")
                || UserDefaults.standard.bool(forKey: "FurlSecondCopy")
        #else
            let allowsSecondCopy = false
        #endif
        // ADR-WS-2026-10-23-001: first of all, before Furl has an item in the menu bar or writes a file.
        if !allowsSecondCopy { FurlRuntime.handOverIfAnotherCopyRuns() }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    /// `kill` and `make kill` quit like the Quit command, so Furl removes its items and records a clean exit.
    private var terminationSource: DispatchSourceSignal?
    private var handOvers: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminationSource = source
        handOvers = FurlRuntime.observeHandOvers()
        FurlRuntime.model.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        FurlRuntime.model.stop()
    }

    /// `furl://` links (AUTO-03). They only show, hide or switch; nothing is removed.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let command = FurlCommand(url: url) else { continue }
            Task { await FurlRuntime.model.handle(command) }
        }
    }

    /// Opening Furl again from Finder or Spotlight shows its settings, the only window it has.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        FurlRuntime.model.openSettings()
        return false
    }
}
