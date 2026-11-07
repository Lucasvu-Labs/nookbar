import Foundation
import NookBarCore
import Observation

/// Accessibility and Screen Recording, as Settings › Permissions and the welcome window's second step show them
/// (PERM-01, PERM-02, PERM-08, PERM-09).
@Observable
public final class PermissionsModel {
    /// The permissions NookBar asks for so far, in the order the pane lists them.
    public let permissions: [Permission] = Permission.allCases
    /// Each permission's state at the last read; nothing before the first.
    public private(set) var states: [Permission: PermissionState] = [:]
    /// The permissions whose System Settings path shows, since Open System Settings was pressed for them.
    public private(set) var pathsShown: Set<Permission> = []
    /// Called with each permission whose state a read changed, for the log.
    @ObservationIgnored public var onChange: ((Permission, PermissionState) -> Void)?

    @ObservationIgnored private let checker: any PermissionChecking
    @ObservationIgnored private let requester: any PermissionRequesting
    @ObservationIgnored private let systemSettings: any SystemSettingsOpening
    @ObservationIgnored private let store: any SettingsStoring

    public init(
        checker: any PermissionChecking,
        requester: any PermissionRequesting,
        systemSettings: any SystemSettingsOpening,
        store: any SettingsStoring
    ) {
        self.checker = checker
        self.requester = requester
        self.systemSettings = systemSettings
        self.store = store
    }

    public func state(of permission: Permission) -> PermissionState {
        states[permission] ?? .notDetermined
    }

    /// Whether the permission's row offers Allow…: while macOS does not grant it (PERM-08).
    public func offersAllow(_ permission: Permission) -> Bool {
        state(of: permission) != .granted
    }

    /// Whether the permission's row notes that it is no longer allowed: granted once, not now (PERM-08).
    public func isTurnedOff(_ permission: Permission) -> Bool {
        state(of: permission) == .revoked
    }

    /// Whether any permission is granted: the welcome window's second step then offers Continue rather than Not Now.
    public var anyGranted: Bool {
        permissions.contains { state(of: $0) == .granted }
    }

    /// Reads every permission with checks that never prompt, and remembers each one seen granted (PERM-02).
    public func refresh() {
        var history = store.settings.permissions
        for permission in permissions {
            let granted = checker.isGranted(permission)
            if granted {
                history[permission].seenGranted = true
            }
            let state = PermissionState.of(granted: granted, record: history[permission])
            if states[permission] != state {
                states[permission] = state
                onChange?(permission, state)
            }
        }
        save(history)
    }

    /// Allow…: asks macOS the first time, and opens System Settings at the permission's pane once NookBar has asked or
    /// the permission was turned off after it was granted, since macOS does not ask again (PERM-01).
    public func allow(_ permission: Permission) {
        var history = store.settings.permissions
        if history[permission].asked || state(of: permission) == .revoked {
            openSystemSettings(permission)
        } else {
            history[permission].asked = true
            save(history)
            _ = requester.request(permission)
        }
        refresh()
    }

    /// Open System Settings: the permission's pane, and its path as text, which shows whatever System Settings opened
    /// at (PERM-09).
    public func openSystemSettings(_ permission: Permission) {
        systemSettings.openPane(for: permission)
        pathsShown.insert(permission)
    }

    private func save(_ history: PermissionHistory) {
        var settings = store.settings
        guard settings.permissions != history else { return }
        settings.permissions = history
        store.update(settings)
    }
}
