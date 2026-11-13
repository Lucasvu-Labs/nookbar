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
