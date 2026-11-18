import AppKit
import NookBarCore
import os

/// System Settings at a permission's pane in Privacy & Security (PERM-09). macOS opens a link to System Settings even
/// when it no longer knows the pane the link names, so Settings also shows the pane's path as text.
@MainActor
public struct SystemSettingsPanes: SystemSettingsOpening {
    /// Privacy & Security, where every permission's pane is.
    public static let privacyAndSecurity = "x-apple.systempreferences:com.apple.preference.security"
    /// Focus, where the user adds NookBar's Focus filter and automations (RULE-13).
    public static let focus = "x-apple.systempreferences:com.apple.Focus-Settings.extension"
    /// Automation, where the user lets NookBar control the app an AppleScript rule names (RULE-14).
    public static let automation = "\(privacyAndSecurity)?Privacy_Automation"

    /// The link to `permission`'s pane: the anchors that System Settings' own search lists on macOS 27.2.
    public static func pane(of permission: Permission) -> String {
        let anchor =
            switch permission {
            case .accessibility: "Privacy_Accessibility"
            case .screenRecording: "Privacy_ScreenCapture"
            case .location: "Privacy_LocationServices"
            case .bluetooth: "Privacy_Bluetooth"
            }
        return "\(privacyAndSecurity)?\(anchor)"
    }

    private let open: (URL) -> Bool

    /// `open` defaults to the workspace; tests pass their own.
    public init(open: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.open = open
    }

    public func openPane(for permission: Permission) {
        if open(link: Self.pane(of: permission)) {
            NookBarLog.app.notice("Opened System Settings at the pane of \(permission.rawValue, privacy: .public)")
        } else if open(link: Self.privacyAndSecurity) {
            NookBarLog.app.notice("Opened System Settings at Privacy & Security")
        } else {
            NookBarLog.app.error("Could not open System Settings")
        }
    }

    /// Privacy & Security at Automation (R4.b of SPEC-FURL-2026-11-10-006), or at its top when that link does not open.
    public func openAutomationPane() {
        if open(link: Self.automation) {
            NookBarLog.app.notice("Opened System Settings at Automation")
        } else if open(link: Self.privacyAndSecurity) {
            NookBarLog.app.notice("Opened System Settings at Privacy & Security")
        } else {
            NookBarLog.app.error("Could not open System Settings")
        }
    }

    /// System Settings at Focus (RULE-13, R10.a); false when nothing opened it, so that Settings says so (R10.d).
    public func openFocus() -> Bool {
        let opened = open(link: Self.focus)
        if opened {
            NookBarLog.app.notice("Opened System Settings at Focus")
        } else {
            NookBarLog.app.error("Could not open System Settings at Focus")
        }
        return opened
    }

    private func open(link: String) -> Bool {
        guard let url = URL(string: link) else { return false }
        return open(url)
    }
}

/// System Settings for NookBar's permission helper (PERM-11, D4 of SPEC-FURL-2026-11-16-001): whether it runs, whether
/// it is the frontmost app, and its largest window at the normal level, which leaves out the smaller authentication
/// sheet. It reads the running apps and the window list's owners, levels and bounds, which macOS gives without Screen
/// Recording, never a window's name or picture (INV3).
extension SystemSettingsPanes: SystemSettingsLocating {
    /// System Settings' bundle identifier.
    public static let bundleIdentifier = "com.apple.systempreferences"

    /// One window of the on-screen list: its owner's process, its level, and its bounds in Quartz's coordinates (from
    /// the main display's top left corner, y growing downwards).
    public struct OwnedWindow: Sendable {
        public var processIdentifier: Int32
        public var layer: Int
        public var bounds: ScreenRect

        public init(processIdentifier: Int32, layer: Int, bounds: ScreenRect) {
            self.processIdentifier = processIdentifier
            self.layer = layer
            self.bounds = bounds
        }
    }

    public func systemSettingsPresence() -> SystemSettingsPresence {
        guard
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier)
                .first(where: { !$0.isTerminated })
        else { return .notRunning }
        let processIdentifier = app.processIdentifier
        let list =
            (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]) ?? []
        let windows = list.compactMap { window -> OwnedWindow? in
            guard let owner = window[kCGWindowOwnerPID as String] as? Int32,
                let layer = window[kCGWindowLayer as String] as? Int,
                let bounds = window[kCGWindowBounds as String] as? [String: Double]
            else { return nil }
            return OwnedWindow(
                processIdentifier: owner, layer: layer,
                bounds: ScreenRect(
                    x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0
                ))
        }
        return SystemSettingsPresence(
            isRunning: true,
            isFrontmost: NSWorkspace.shared.frontmostApplication?.processIdentifier == processIdentifier,
            window: Self.mainWindow(
                of: processIdentifier, in: windows, mainDisplayHeight: Double(CGDisplayBounds(CGMainDisplayID()).height)
            ))
    }

    /// The largest window of `processIdentifier` at the normal level, in AppKit's coordinates (y growing upwards from
    /// the main display's bottom edge, which is `mainDisplayHeight` below its top); nil when it has none on screen.
    nonisolated public static func mainWindow(
        of processIdentifier: Int32, in windows: [OwnedWindow], mainDisplayHeight: Double
    ) -> ScreenRect? {
        let candidates = windows.filter { window in
            window.processIdentifier == processIdentifier && window.layer == 0 && window.bounds.width > 0
                && window.bounds.height > 0
        }
        guard
            let largest = candidates.max(by: {
                $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height
            })
        else { return nil }
        let bounds = largest.bounds
        return ScreenRect(
            x: bounds.x, y: mainDisplayHeight - bounds.y - bounds.height, width: bounds.width, height: bounds.height)
    }
}
