import NookBarCore
import SwiftUI

/// Settings › Permissions (PERM-04, PERM-08): one row per permission. NookBar's menu and Settings need none of them.
struct PermissionsPane: View {
    @Bindable var model: PermissionsModel

    var body: some View {
        Form {
            ForEach(model.permissions, id: \.self) { permission in
                Section {
                    PermissionRow(model: model, permission: permission)
                }
            }
            Section {
                Text(
                    "NookBar asks only when you press Allow…, and its menu and Settings work without these permissions.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// A permission's row, in Settings and in the welcome window: its state, what it is for, Allow… while it is not
/// granted, Open System Settings with the pane's path, Restart NookBar for Screen Recording once its pane was opened,
/// and a note once it was turned off (PERM-08, PERM-09, PERM-12).
struct PermissionRow: View {
    @Bindable var model: PermissionsModel
    let permission: Permission

    var body: some View {
        let state = model.state(of: permission)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(permission.title).font(.headline)
                Spacer()
                Label(state.label, systemImage: state == .granted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(state == .granted ? Color.green : Color.secondary)
            }
            Text(permission.purpose)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if permission == .accessibility, model.scannerLacksAccessibility {
                Label(Permission.scannerNote, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.isTurnedOff(permission) {
                Label(permission.turnedOffNote, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.offersAllow(permission) {
                    Button(String(localized: "Allow…", bundle: .module)) { model.allow(permission) }
                }
                Button(String(localized: "Open System Settings", bundle: .module)) {
                    model.openSystemSettings(permission)
                }
                if model.offersRestart(permission) {
                    // macOS applies Screen Recording only to a NookBar that starts after the grant (PERM-12).
                    Button(String(localized: "Restart NookBar", bundle: .module)) { model.restart() }
                }
            }
            if model.pathsShown.contains(permission) {
                Text(permission.systemSettingsPath)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }
}

extension Permission {
    var title: String {
        switch self {
        case .accessibility: String(localized: "Accessibility", bundle: .module)
        case .screenRecording: String(localized: "Screen Recording", bundle: .module)
        case .location: String(localized: "Location", bundle: .module)
        case .bluetooth: String(localized: "Bluetooth", bundle: .module)
        }
    }

    /// What the permission is for; the features that use it arrive in later slices (PERM-04).
    var purpose: String {
        switch self {
        case .accessibility:
            String(
                localized:
                    "Lets NookBar read, move and click menu bar items. Hiding and showing items work without it.",
                bundle: .module)
        case .screenRecording:
            String(
                localized:
                    "Optional. Lets NookBar show pictures of menu bar items. macOS applies it the next time NookBar starts.",
                bundle: .module)
        case .location:
            String(
                localized:
                    "Only for Wi-Fi rules: macOS gives the name of the Wi-Fi network only to apps it lets use Location. NookBar reads no position.",
                bundle: .module)
        case .bluetooth:
            String(
                localized: "Only for Bluetooth rules: lets NookBar see which Bluetooth devices connect.",
                bundle: .module)
        }
    }

    /// The note of a permission granted once and not now: what NookBar cannot do without it, and the way back when
    /// System Settings still shows it on, as it does when NookBar was signed again (PERM-08).
    var turnedOffNote: String {
        switch self {
        case .accessibility:
            String(
                localized:
                    "Accessibility is no longer allowed for this copy of NookBar. NookBar can't read, move or click menu bar items until it is allowed again; if System Settings shows NookBar on, turn it off and on again.",
                bundle: .module)
        case .screenRecording:
            String(
                localized:
                    "Screen Recording is no longer allowed for this copy of NookBar. NookBar can't show pictures of menu bar items until it is allowed again; if System Settings shows NookBar on, turn it off and on again.",
                bundle: .module)
        case .location:
            String(
                localized:
                    "Location is no longer allowed for NookBar, so its Wi-Fi rules wait. Allow it again in System Settings, where Location Services must be on too.",
                bundle: .module)
        case .bluetooth:
            String(
                localized:
                    "Bluetooth is no longer allowed for NookBar, so its Bluetooth rules wait. Allow it again in System Settings.",
                bundle: .module)
        }
    }

    /// The note of Accessibility when NookBar's own check says granted but NookBarScanner, which makes the
    /// Accessibility calls, is not trusted (SCAN-06).
    static var scannerNote: String {
        String(
            localized:
                "NookBarScanner, the part of NookBar that reads menu bar items, is not allowed to use Accessibility. In System Settings, turn NookBar off and on again.",
            bundle: .module)
    }

    /// Where the permission's pane is, as System Settings names it on the running macOS (PERM-09).
    var systemSettingsPath: String {
        systemSettingsPath(macOS: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    /// The path on macOS `major`: macOS 27 calls the Accessibility pane of Privacy & Security "Device Control and Data
    /// Access", as its anchor `Privacy_Accessibility` showed on 27.2.
    func systemSettingsPath(macOS major: Int) -> String {
        switch self {
        case .accessibility where major >= 27:
            String(localized: "System Settings › Privacy & Security › Device Control and Data Access", bundle: .module)
        case .accessibility:
            String(localized: "System Settings › Privacy & Security › Accessibility", bundle: .module)
        case .screenRecording:
            String(
                localized: "System Settings › Privacy & Security › Screen & System Audio Recording", bundle: .module)
        case .location: String(localized: "System Settings › Privacy & Security › Location Services", bundle: .module)
        case .bluetooth: String(localized: "System Settings › Privacy & Security › Bluetooth", bundle: .module)
        }
    }
}

extension PermissionState {
    /// The state as a permission's row says it (PERM-08, R7 of slice 9).
    var label: String {
        switch self {
        case .granted: String(localized: "Allowed", bundle: .module)
        case .restricted: String(localized: "Restricted", bundle: .module)
        case .notNeeded: String(localized: "Not needed", bundle: .module)
        case .notDetermined, .denied, .revoked: String(localized: "Not allowed", bundle: .module)
        }
    }
}
