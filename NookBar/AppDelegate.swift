import AppKit

/// Entry point. NookBar is a menu bar agent (`LSUIElement`): no Dock icon and no window at launch.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var runtime: NookBarRuntime?

    static func main() {
        // ADR-WS-2026-10-23-001: before any status item, window or file exists.
        NookBarRuntime.handOverIfAnotherCopyRuns()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
            if NookBarProbes.isRequested {
                Task { await NookBarProbes.run() }
                return
            }
            if let folder = NookBarSnapshots.folder {
                Task { await NookBarSnapshots.run(in: folder) }
                return
            }
        #endif
        runtime = NookBarRuntime()
    }

    /// Opening NookBar again, from Finder or with `open`, shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        runtime?.openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        runtime?.stop()
    }
}
