import AppKit
import NookBarCore
import NookBarPlatform
import NookBarStorage
import NookBarUI

/// The composition root: the only place that wires FurlPlatform and FurlStorage adapters into FurlUI. The app
/// delegate, AppleScript commands and App Intents share this one model.
enum FurlRuntime {
    static let model: FurlModel = {
        let services = FurlServices(
            reader: SystemMenuBarReader(),
            mover: CommandDragMover(),
            clicker: ItemClicker(),
            icons: ScreenCaptureIcons(),
            surroundings: SystemMenuBarSurroundings(),
            pointer: MenuBarPointerMonitor(),
            hotKeys: CarbonHotKeys(),
            ruleEvents: SystemRuleEvents(),
            scripts: ShellScriptRunner(),
            approvals: CommandApprovals(),
            spacing: SystemSpacingPreferences(),
            permissions: SystemPermissions(),
            loginItem: SystemLoginItem(),
            language: AppLanguagePreference(),
            relauncher: AppRelauncher(),
            scanner: ScannerServiceClient(),
            store: FurlFileStore(),
            session: SessionMarker(),
            version: Bundle.main.versionDescription,
            concealer: SystemStatusItemConcealer())
        return FurlModel(services: services, logo: NSImage(resource: .menuBarIcon))
    }()

    /// Ends this copy if another copy of Furl already runs, after bringing that one forward (ADR-WS-2026-10-23-001).
    /// Runs before `model`, which puts Furl's items in the menu bar and writes its session marker.
    static func handOverIfAnotherCopyRuns() {
        SingleCopyLaunch.handOverIfAnotherCopyRuns()
    }

    /// A copy that started later has quit for this one, which reopens as when Furl is opened again from Finder:
    /// `AppDelegate.applicationShouldHandleReopen` opens Settings.
    static func observeHandOvers() -> NSObjectProtocol {
        SingleCopyLaunch.observeHandOvers()
    }
}

extension Bundle {
    /// "0.1.0 (1)": marketing version and build number.
    fileprivate var versionDescription: String {
        let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }
}
