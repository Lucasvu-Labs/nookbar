import NookBarCore
import ServiceManagement
import os

/// NookBar as its own login item, through `SMAppService.mainApp` (LOGIN-01). NookBar calls `register` and
/// `unregister` only when the user turns Open at login on or off (LOGIN-02).
@MainActor
public struct MainAppLoginItem: LoginItemManaging {
    public init() {}

    public var status: LoginItemStatus {
        Self.status(of: SMAppService.mainApp.status)
    }

    public func register() throws {
        do {
            try SMAppService.mainApp.register()
            NookBarLog.app.notice("Registered NookBar as a login item")
        } catch {
            NookBarLog.app.error(
                "Could not register NookBar as a login item: \(NookBarLog.describe(error), privacy: .public)")
            throw error
        }
    }

    public func unregister() throws {
        do {
            try SMAppService.mainApp.unregister()
            NookBarLog.app.notice("Unregistered NookBar as a login item")
        } catch {
            NookBarLog.app.error(
                "Could not unregister NookBar as a login item: \(NookBarLog.describe(error), privacy: .public)")
            throw error
        }
    }

    public func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// `SMAppService`'s status as NookBarCore names it; a status a later macOS adds reads as not found.
    public nonisolated static func status(of status: SMAppService.Status) -> LoginItemStatus {
        switch status {
        case .enabled: .enabled
        case .notRegistered: .notRegistered
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        @unknown default: .notFound
        }
    }
}
