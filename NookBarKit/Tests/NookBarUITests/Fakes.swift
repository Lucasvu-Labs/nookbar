import Foundation
import NookBarCore

@testable import NookBarUI

final class FakeLanguageStore: LanguagePreferenceStoring {
    var appleLanguages: [String]?

    init(_ appleLanguages: [String]? = nil) {
        self.appleLanguages = appleLanguages
    }
}

final class FakeRestarter: AppRestarting {
    var restarts = 0

    func restart() {
        restarts += 1
    }
}

final class FakeSettingsStore: SettingsStoring {
    var settings: NookBarSettings
    var updates = 0

    init(_ settings: NookBarSettings = .defaults) {
        self.settings = settings
    }

    func update(_ settings: NookBarSettings) {
        self.settings = settings
        updates += 1
    }

    func flush() {}
}

final class FakeCopier: TextCopying {
    var copied: [String] = []

    func copy(_ text: String) {
        copied.append(text)
    }
}

final class FakeDataFolder: DataFolderShowing {
    var opened = 0
    var revealed = 0
    var newestSetAside: String?
    var failure: (any Error)?

    func open() throws {
        if let failure { throw failure }
        opened += 1
    }

    func revealNewestSetAside() {
        revealed += 1
    }
}

final class FakeLogs: LogExporting, @unchecked Sendable {
    var exports: [URL] = []

    func exportLastHour(to url: URL) throws -> Int {
        exports.append(url)
        return 12
    }
}

extension AboutModel {
    static func fake(
        setAside: SetAsideNotice? = nil,
        copier: FakeCopier = FakeCopier(),
        dataFolder: FakeDataFolder = FakeDataFolder(),
        logs: FakeLogs = FakeLogs()
    ) -> AboutModel {
        AboutModel(
            version: "0.1 (7)", setAside: setAside, diagnostics: { "NookBar 0.1 (7)" }, copier: copier,
            dataFolder: dataFolder, logs: logs)
    }
}

/// What macOS grants, as the permission checks would read it.
final class FakePermissionChecker: PermissionChecking {
    var granted: Set<Permission>
    var reads = 0

    init(granted: Set<Permission> = []) {
        self.granted = granted
    }

    func isGranted(_ permission: Permission) -> Bool {
        reads += 1
        return granted.contains(permission)
    }
}

/// Records each request instead of asking macOS.
final class FakePermissionRequester: PermissionRequesting {
    var requests: [Permission] = []

    func request(_ permission: Permission) -> Bool {
        requests.append(permission)
        return false
    }
}

/// Records each pane System Settings would open.
final class FakeSystemSettings: SystemSettingsOpening {
    var opened: [Permission] = []

    func openPane(for permission: Permission) {
        opened.append(permission)
    }
}

/// A login item whose status the test sets; `register` and `unregister` move it as macOS would, or throw.
final class FakeLoginItem: LoginItemManaging {
    var status: LoginItemStatus
    /// The status a successful register leaves, such as `requiresApproval`.
    var afterRegister: LoginItemStatus = .enabled
    var failure: (any Error)?
    /// The status a failed register or unregister leaves, as when NookBar was registered meanwhile.
    var afterFailure: LoginItemStatus?
    var registrations = 0
    var unregistrations = 0
    var openedSystemSettings = 0

    init(_ status: LoginItemStatus = .notRegistered) {
        self.status = status
    }

    func register() throws {
        registrations += 1
        try fail()
        status = afterRegister
    }

    func unregister() throws {
        unregistrations += 1
        try fail()
        status = .notRegistered
    }

    private func fail() throws {
        guard let failure else { return }
        if let afterFailure {
            status = afterFailure
        }
        throw failure
    }

    func openSystemSettings() {
        openedSystemSettings += 1
    }
}

extension PermissionsModel {
    static func fake(
        store: any SettingsStoring = FakeSettingsStore(),
        checker: FakePermissionChecker = FakePermissionChecker(),
        requester: FakePermissionRequester = FakePermissionRequester(),
        systemSettings: FakeSystemSettings = FakeSystemSettings()
    ) -> PermissionsModel {
        PermissionsModel(checker: checker, requester: requester, systemSettings: systemSettings, store: store)
    }
}

extension LoginItemModel {
    static func fake(_ item: FakeLoginItem = FakeLoginItem()) -> LoginItemModel {
        LoginItemModel(item: item)
    }
}
