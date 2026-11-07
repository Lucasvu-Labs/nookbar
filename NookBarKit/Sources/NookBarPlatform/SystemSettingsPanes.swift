import AppKit
import NookBarCore
import os

/// System Settings at a permission's pane in Privacy & Security (PERM-09). macOS opens a link to System Settings even
/// when it no longer knows the pane the link names, so Settings also shows the pane's path as text.
@MainActor
public struct SystemSettingsPanes: SystemSettingsOpening {
    /// Privacy & Security, where every permission's pane is.
    public static let privacyAndSecurity = "x-apple.systempreferences:com.apple.preference.security"

    /// The link to `permission`'s pane: the anchors that System Settings' own search lists on macOS 27.2.
    public static func pane(of permission: Permission) -> String {
        let anchor =
            switch permission {
            case .accessibility: "Privacy_Accessibility"
            case .screenRecording: "Privacy_ScreenCapture"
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

    private func open(link: String) -> Bool {
        guard let url = URL(string: link) else { return false }
        return open(url)
    }
}
