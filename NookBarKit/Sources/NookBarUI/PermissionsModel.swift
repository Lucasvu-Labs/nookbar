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
    /// NookBarScanner's latest answer about its own Accessibility trust (SCAN-06), which stands until the next one.
    public private(set) var scannerTrust: ScannerTrust = .noAnswerYet
    /// Called with each permission whose state a read changed, for the log.
    @ObservationIgnored public var onChange: ((Permission, PermissionState) -> Void)?
    /// Called when the app's own Accessibility check reads granted after it read not granted, so that NookBar reads
    /// the menu bar again (HIDE-30).
    @ObservationIgnored public var onAccessibilityGranted: (() -> Void)?

    /// How often NookBar reads the permissions again while a window shows Accessibility as not allowed (HIDE-30).
    public static let watchInterval: Duration = .seconds(1)

    /// The windows that may show Accessibility as not allowed.
    public enum WatchSource: Hashable, Sendable {
        case settings
        case welcome
    }

    @ObservationIgnored private let checker: any PermissionChecking
    @ObservationIgnored private let requester: any PermissionRequesting
    @ObservationIgnored private let systemSettings: any SystemSettingsOpening
    @ObservationIgnored private let store: any SettingsStoring
    @ObservationIgnored private let interval: Duration
    /// NookBar's own check of each permission at the last read.
    @ObservationIgnored private var appGranted: [Permission: Bool] = [:]
    /// The windows on screen that show Accessibility, and the loop that reads it again while one does.
    @ObservationIgnored private var watchers: Set<WatchSource> = []
    @ObservationIgnored private var watch: Task<Void, Never>?

    public init(
        checker: any PermissionChecking,
        requester: any PermissionRequesting,
        systemSettings: any SystemSettingsOpening,
        store: any SettingsStoring,
        watchInterval: Duration = PermissionsModel.watchInterval
    ) {
        self.checker = checker
        self.requester = requester
        self.systemSettings = systemSettings
        self.store = store
        self.interval = watchInterval
    }

    /// Whether Accessibility is not allowed only because NookBarScanner, which makes the Accessibility calls, is not
    /// trusted while NookBar's own check is (SCAN-06): its note then names NookBarScanner.
    public var scannerLacksAccessibility: Bool {
        appGranted[.accessibility] == true && scannerTrust == .notTrusted
    }

    /// Whether NookBar reads the permissions every `watchInterval` now.
    public var isWatching: Bool {
        watch != nil
    }

    /// Takes NookBarScanner's answer about its own trust: the Accessibility state follows it at once, whatever NookBar's
    /// own check last read (PERM-03).
    public func noteScanner(trusted: Bool) {
        let trust: ScannerTrust = trusted ? .trusted : .notTrusted
        guard trust != scannerTrust else { return }
        scannerTrust = trust
        updateStates(store.settings.permissions)
        updateWatch()
    }

    /// Whether `source` is on screen showing Accessibility; while one is and Accessibility is not allowed, NookBar
    /// reads the permissions every `watchInterval` (HIDE-30).
    public func setWatching(_ watching: Bool, for source: WatchSource) {
        if watching {
            watchers.insert(source)
        } else {
            watchers.remove(source)
        }
        updateWatch()
    }

    /// Runs the loop while a window is on screen and Accessibility is not allowed, and stops it otherwise.
    private func updateWatch() {
        let needed = !watchers.isEmpty && state(of: .accessibility) != .granted
        if needed, watch == nil {
            let interval = interval
            watch = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: interval)
                    guard !Task.isCancelled else { return }
                    // Explicitly on the main actor, as `MenuBarModel` does after its awaits; the loop ends with the
                    // model.
                    let alive = await MainActor.run { () -> Bool in
                        guard let self else { return false }
                        self.refresh()
                        return true
                    }
                    guard alive else { return }
                }
            }
        } else if !needed, let running = watch {
            running.cancel()
            watch = nil
        }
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

    /// Reads every permission with checks that never prompt, and remembers each one seen granted (PERM-02). When
    /// NookBar's own Accessibility check turns granted, it calls `onAccessibilityGranted` (HIDE-30).
    public func refresh() {
        _ = read()
    }

    /// Reads every permission as `refresh()` does when the user comes back to NookBar. When NookBar's own Accessibility
    /// check reads granted while NookBarScanner last said it is not trusted, it calls `onAccessibilityGranted` too, so
    /// that NookBarScanner is asked again: turning NookBar off and on in System Settings, as the scanner's note asks,
    /// changes nothing NookBar's own check can see while NookBar's windows are covered (R9, review finding F4).
    public func refreshAfterActivation() {
        if !read(), scannerLacksAccessibility {
            onAccessibilityGranted?()
        }
    }

    /// `refresh()`, returning whether it called `onAccessibilityGranted`.
    private func read() -> Bool {
        var history = store.settings.permissions
        var granted = false
        for permission in permissions {
            let now = checker.isGranted(permission)
            if permission == .accessibility, now, appGranted[permission] == false {
                granted = true
            }
            appGranted[permission] = now
            if now {
                history[permission].seenGranted = true
            }
        }
        updateStates(history)
        save(history)
        updateWatch()
        if granted {
            onAccessibilityGranted?()
        }
        return granted
    }

    /// Each permission's state from NookBar's own check, what it remembers, and, for Accessibility, NookBarScanner's
    /// answer: a scanner that is not trusted makes it not allowed (SCAN-06).
    private func updateStates(_ history: PermissionHistory) {
        for permission in permissions {
            guard let granted = appGranted[permission] else { continue }
            let effective = granted && !(permission == .accessibility && scannerTrust == .notTrusted)
            let state = PermissionState.of(granted: effective, record: history[permission])
            if states[permission] != state {
                states[permission] = state
                onChange?(permission, state)
            }
        }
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
