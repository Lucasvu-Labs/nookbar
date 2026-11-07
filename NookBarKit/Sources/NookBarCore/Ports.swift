import Foundation

/// NookBar's own `AppleLanguages` preference: the key in its own defaults domain, never the global one.
public protocol LanguagePreferenceStoring: AnyObject {
    var appleLanguages: [String]? { get set }
}

/// Restarts NookBar so that a new interface language takes effect.
@MainActor
public protocol AppRestarting {
    func restart()
}

/// Asks the NookBarScanner service for its version.
public protocol ScannerConnecting: Sendable {
    func version() async throws -> String
}

/// NookBar's settings as `settings.json` keeps them (DATA-01, DATA-02, SETT-03).
@MainActor
public protocol SettingsStoring: AnyObject {
    /// The settings read at launch, with defaults where the file had none, and every change since.
    var settings: NookBarSettings { get }
    /// Takes a change. It is saved once 300 ms pass without another one, and never when nothing changed.
    func update(_ settings: NookBarSettings)
    /// Saves a change that is still waiting, as NookBar quits.
    func flush()
}

/// Puts text on the pasteboard, as Copy Diagnostics does (DIAG-01).
@MainActor
public protocol TextCopying {
    func copy(_ text: String)
}

/// NookBar's data folder in Finder (DIAG-02).
@MainActor
public protocol DataFolderShowing {
    /// Creates the folder with mode 0700 when it is missing, then opens it in Finder.
    func open() throws
    /// The file name of the newest set-aside copy of a data file, if there is one.
    var newestSetAside: String? { get }
    /// Selects the newest set-aside copy in Finder.
    func revealNewestSetAside()
}

/// NookBar's own log entries (DIAG-06).
public protocol LogExporting: Sendable {
    /// Writes NookBar's entries of the last hour to `url`, private values redacted as the log redacts them, and returns
    /// how many it wrote.
    func exportLastHour(to url: URL) throws -> Int
}

/// Reads whether macOS grants a permission, with checks that never show a prompt (PERM-02, ADR-FURL-2026-11-07-001).
@MainActor
public protocol PermissionChecking {
    func isGranted(_ permission: Permission) -> Bool
}

/// Asks macOS for a permission (PERM-01, ADR-FURL-2026-11-07-001): the only call that may show macOS's prompt, which
/// NookBar makes only when the user presses Allow….
@MainActor
public protocol PermissionRequesting {
    /// Asks macOS for `permission`, and returns whether it is granted now; macOS answers the prompt later.
    @discardableResult
    func request(_ permission: Permission) -> Bool
}

/// System Settings at a permission's pane (PERM-09).
@MainActor
public protocol SystemSettingsOpening {
    /// Opens Privacy & Security at `permission`'s pane, or at its top when that pane's link does not open.
    func openPane(for permission: Permission)
}

/// NookBar as a login item, which opens it when the user logs in (LOGIN-01, LOGIN-02).
@MainActor
public protocol LoginItemManaging {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    /// Login Items in System Settings, where the user approves a login item.
    func openSystemSettings()
}
