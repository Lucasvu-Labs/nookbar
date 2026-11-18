import Foundation
import NookBarCore
import Observation

/// The permissions as Settings › Permissions and the welcome window's second step show them (PERM-01, PERM-02,
/// PERM-08, PERM-09): Accessibility and Screen Recording in both, Location and Bluetooth in Settings only, read only
/// while a rule needs them or the Settings window is open, and Not needed while no rule does (PERM-05, R7 of slice 9).
@Observable
public final class PermissionsModel {
    /// The permissions NookBar asks for, in the order Settings › Permissions lists them.
    public let permissions: [Permission] = Permission.allCases
    /// The permissions the welcome window offers (ONB-01).
    public let welcomePermissions: [Permission] = Permission.welcome
    /// Location and Bluetooth as the rules need them (PERM-05), which `RulesController` reports.
    public private(set) var needed: Set<Permission> = []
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
    /// The permission NookBar's helper beside System Settings is for, while one is asked for (PERM-11): set when NookBar
    /// opens System Settings for Accessibility or Screen Recording while its own check does not grant it, cleared once
    /// that check grants it or the helper closes (R3, R4 of SPEC-FURL-2026-11-16-001); also set, read as allowed, when
    /// Open System Settings is pressed while the row reads Allowed (R1 of SPEC-FURL-2026-11-18-007).
    public private(set) var helper: Permission?
    /// Whether the helper was asked for while its permission's row read Allowed (R1, R2 of SPEC-FURL-2026-11-18-007):
    /// macOS keeps a running NookBar's answer until a switch changes, so a row removed with − still reads Allowed, and
    /// that helper says how to list NookBar again or to restart it. NookBar's own check allowing the permission does
    /// not close it; reading it not allowed turns it into the usual helper.
    public private(set) var helperReadsAllowed = false
    /// Called with the helper's permission each time one is asked for, and with nil when it closes, for its controller.
    @ObservationIgnored public var onHelper: ((Permission?) -> Void)?
    /// Called when a helper closes, with why, for the log (R7).
    @ObservationIgnored public var onHelperEnd: ((Permission, HelperEnd) -> Void)?

    /// Why the permission helper closed (R7 of SPEC-FURL-2026-11-16-001).
    public enum HelperEnd: String, Sendable {
        /// NookBar's own check grants the permission.
        case allowed
        /// The user pressed the helper's close button.
        case closed
        /// Another permission's helper was asked for.
        case replaced
        /// System Settings quit, or did not run 5 s after the request.
        case noSystemSettings = "no-system-settings"
        /// System Settings stayed behind other apps for 10 minutes.
        case timedOut = "timed-out"
    }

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
    /// Restart NookBar for Screen Recording (PERM-12), and for Accessibility on a helper asked for while its row read
    /// Allowed (R3 of SPEC-FURL-2026-11-18-007).
    @ObservationIgnored private let restarter: (any AppRestarting)?
    @ObservationIgnored private let accessibilityRestarter: (any AppRestarting)?
    @ObservationIgnored private let interval: Duration
    /// NookBar's own check of each permission at the last read.
    @ObservationIgnored private var appGranted: [Permission: Bool] = [:]
    /// macOS's answer for Location and Bluetooth at the last read, when they were read.
    @ObservationIgnored private var authorizations: [Permission: PermissionAuthorization] = [:]
    /// Whether the Settings window is on screen, where Location and Bluetooth are read even when no rule needs them.
    @ObservationIgnored private var settingsOpen = false
    /// The windows on screen that show Accessibility, and the loop that reads it again while one does.
    @ObservationIgnored private var watchers: Set<WatchSource> = []
    @ObservationIgnored private var watch: Task<Void, Never>?

    public init(
        checker: any PermissionChecking,
        requester: any PermissionRequesting,
        systemSettings: any SystemSettingsOpening,
        store: any SettingsStoring,
        restarter: (any AppRestarting)? = nil,
        accessibilityRestarter: (any AppRestarting)? = nil,
        watchInterval: Duration = PermissionsModel.watchInterval
    ) {
        self.checker = checker
        self.requester = requester
        self.systemSettings = systemSettings
        self.store = store
        self.restarter = restarter
        self.accessibilityRestarter = accessibilityRestarter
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

    /// Runs the loop while a window is on screen and Accessibility is not allowed, or while the permission helper is
    /// asked for (R4.a of SPEC-FURL-2026-11-16-001), and stops it otherwise.
    private func updateWatch() {
        let needed = (!watchers.isEmpty && state(of: .accessibility) != .granted) || helper != nil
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

    /// Whether the permission's row offers Allow…: while macOS does not grant it (PERM-08), and for Location and
    /// Bluetooth only while a rule needs them and no configuration profile restricts them (PERM-05, R7.c, R7.d).
    public func offersAllow(_ permission: Permission) -> Bool {
        ![.granted, .restricted, .notNeeded].contains(state(of: permission))
    }

    /// Whether the permission's row notes that it is no longer allowed: granted once, not now (PERM-08).
    public func isTurnedOff(_ permission: Permission) -> Bool {
        state(of: permission) == .revoked
    }

    /// Whether any permission the welcome window offers is granted: its second step then offers Continue rather than
    /// Not Now.
    public var anyGranted: Bool {
        welcomePermissions.contains { state(of: $0) == .granted }
    }

    /// The permissions macOS grants now that the rules care for: Location, Bluetooth and Accessibility (R7 of slice 9).
    public var ruleGrants: Set<Permission> {
        Set([Permission.location, .bluetooth, .accessibility].filter { state(of: $0) == .granted })
    }

    /// Takes the permissions the rules need: Location and Bluetooth are read while one does (PERM-05).
    public func setNeeded(_ needed: Set<Permission>) {
        let needed = needed.filter(\.isForRules)
        guard needed != self.needed else { return }
        self.needed = needed
        refresh()
    }

    /// Whether the Settings window is on screen: while it is, Location and Bluetooth are read to show their state.
    public func setSettingsOpen(_ open: Bool) {
        guard open != settingsOpen else { return }
        settingsOpen = open
        if open {
            refresh()
        }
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
        for permission in permissions where permission.isForRules {
            // Location and Bluetooth are read only while a rule needs them or Settings is open (R7).
            guard needed.contains(permission) || settingsOpen else {
                authorizations[permission] = nil
                continue
            }
            let authorization = checker.authorization(permission)
            authorizations[permission] = authorization
            if authorization == .granted {
                history[permission].seenGranted = true
            }
        }
        for permission in permissions where !permission.isForRules {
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
        defer { updateRuleStates(history) }
        for permission in permissions where !permission.isForRules {
            guard let granted = appGranted[permission] else { continue }
            let effective = granted && !(permission == .accessibility && scannerTrust == .notTrusted)
            let state = PermissionState.of(granted: effective, record: history[permission])
            if states[permission] != state {
                states[permission] = state
                onChange?(permission, state)
            }
        }
        // The helper is there to get NookBar into the list and switched on, which NookBar's own check shows; a
        // NookBarScanner that is not trusted is the row's note (R4.a, R3.d of SPEC-FURL-2026-11-16-001). One asked
        // for while the row read Allowed stays until it is closed, and turns into the usual helper once NookBar's own
        // check reads the permission not allowed (R2 of SPEC-FURL-2026-11-18-007).
        if let helper, let granted = appGranted[helper] {
            if granted, !helperReadsAllowed {
                closeHelper(.allowed)
            } else if !granted, helperReadsAllowed {
                helperReadsAllowed = false
                onHelper?(helper)
            }
        }
    }

    /// Location's and Bluetooth's states (R7 of slice 9). Not needed is where they start, so it is not reported as a
    /// change until they have been something else, which keeps the log quiet while no rule needs them.
    private func updateRuleStates(_ history: PermissionHistory) {
        for permission in permissions where permission.isForRules {
            let authorization = authorizations[permission] ?? .notGranted
            let state = PermissionState.of(
                authorization, record: history[permission], needed: needed.contains(permission))
            let before = states[permission]
            guard before != state else { continue }
            states[permission] = state
            if before != nil || state != .notNeeded {
                onChange?(permission, state)
            }
        }
    }

    /// Allow…: for Accessibility and Screen Recording, asks macOS on every press, so that macOS lists NookBar again when
    /// its row was removed, then opens System Settings at the permission's pane with the helper beside it (PERM-01,
    /// ADR-FURL-2026-11-16-001). Location and Bluetooth: asks while macOS answers Not determined, and opens System
    /// Settings otherwise (R7 of slice 9).
    public func allow(_ permission: Permission) {
        var history = store.settings.permissions
        if permission.isForRules {
            // macOS says itself whether it has asked: it asks while it answers Not determined (R7).
            if checker.authorization(permission) == .notDetermined {
                history[permission].asked = true
                save(history)
                _ = requester.request(permission)
            } else {
                openSystemSettings(permission)
            }
            refresh()
            return
        }
        history[permission].asked = true
        save(history)
        _ = requester.request(permission)
        openSystemSettings(permission)
        refresh()
    }

    /// Open System Settings: the permission's pane, and its path as text, which shows whatever System Settings opened
    /// at (PERM-09). For Accessibility or Screen Recording that NookBar's own check does not grant, it asks for the
    /// helper beside System Settings too (PERM-11, R3 of SPEC-FURL-2026-11-16-001), and for one whose row reads Allowed,
    /// the helper read as allowed; when only NookBarScanner is not trusted, for none (R1 of SPEC-FURL-2026-11-18-007).
    public func openSystemSettings(_ permission: Permission) {
        systemSettings.openPane(for: permission)
        pathsShown.insert(permission)
        guard welcomePermissions.contains(permission) else { return }
        if appGranted[permission] != true {
            askForHelper(permission, readsAllowed: false)
        } else if state(of: permission) == .granted {
            // Not a stray helper for an allowed permission: macOS does not tell a running NookBar that its row was
            // removed with −, so this row may read Allowed wrongly (PERM-11, finding 34 of nookbar-v1.md).
            askForHelper(permission, readsAllowed: true)
        }
    }

    /// Asks for the helper for `permission`, which replaces another permission's (R4.b); asking again for the same one
    /// asks its controller to start over.
    private func askForHelper(_ permission: Permission, readsAllowed: Bool) {
        if let current = helper, current != permission {
            helper = nil
            helperReadsAllowed = false
            onHelperEnd?(current, .replaced)
        }
        helper = permission
        helperReadsAllowed = readsAllowed
        onHelper?(permission)
        updateWatch()
    }

    /// Closes the permission helper, saying why (R4, R7 of SPEC-FURL-2026-11-16-001); nothing happens when none is
    /// asked for.
    public func closeHelper(_ end: HelperEnd = .closed) {
        guard let permission = helper else { return }
        helper = nil
        helperReadsAllowed = false
        onHelperEnd?(permission, end)
        onHelper?(nil)
        updateWatch()
    }

    /// Whether the row offers Restart NookBar (PERM-12, R6 of SPEC-FURL-2026-11-16-001): Screen Recording, not allowed,
    /// once NookBar opened System Settings for it in this run, since macOS applies it only to a NookBar that starts
    /// after the grant.
    public func offersRestart(_ permission: Permission) -> Bool {
        permission == .screenRecording && restarter != nil && pathsShown.contains(.screenRecording)
            && state(of: .screenRecording) != .granted
    }

    /// Restart NookBar (R6.c).
    public func restart() {
        restarter?.restart()
    }

    /// What the helper shows while one is asked for (R3, R6 of SPEC-FURL-2026-11-16-001): Restart NookBar as the rows
    /// offer it, or, read as allowed, whenever the helper's permission has a restarter (R1 of SPEC-FURL-2026-11-18-007).
    public var helperContent: PermissionHelperContent? {
        guard let helper else { return nil }
        let offersRestart = helperReadsAllowed ? restarter(for: helper) != nil : offersRestart(helper)
        return PermissionHelperContent(
            permission: helper, offersRestart: offersRestart, readsAllowed: helperReadsAllowed)
    }

    /// Restart NookBar on the helper, through the restarter of its permission, so that the log says why (R6.c of
    /// SPEC-FURL-2026-11-16-001, R3 of SPEC-FURL-2026-11-18-007).
    public func restartFromHelper() {
        restarter(for: helper ?? .screenRecording)?.restart()
    }

    private func restarter(for permission: Permission) -> (any AppRestarting)? {
        permission == .accessibility ? accessibilityRestarter : restarter
    }

    private func save(_ history: PermissionHistory) {
        var settings = store.settings
        guard settings.permissions != history else { return }
        settings.permissions = history
        store.update(settings)
    }
}
