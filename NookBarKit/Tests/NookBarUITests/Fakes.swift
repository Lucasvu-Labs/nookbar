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
    /// How many times a change was written at once, and what `settings.json` held after the last of them.
    var flushes = 0
    var flushed: NookBarSettings?

    init(_ settings: NookBarSettings = .defaults) {
        self.settings = settings
    }

    func update(_ settings: NookBarSettings) {
        self.settings = settings
        updates += 1
    }

    func flush() {
        flushes += 1
        flushed = settings
    }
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
    /// Location's and Bluetooth's answers; a permission not here and not granted is not determined.
    var answers: [Permission: PermissionAuthorization] = [:]
    var ruleReads = 0

    init(granted: Set<Permission> = []) {
        self.granted = granted
    }

    func isGranted(_ permission: Permission) -> Bool {
        reads += 1
        return granted.contains(permission)
    }

    func authorization(_ permission: Permission) -> PermissionAuthorization {
        guard permission.isForRules else { return isGranted(permission) ? .granted : .notGranted }
        ruleReads += 1
        return granted.contains(permission) ? .granted : answers[permission] ?? .notDetermined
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
    var focusOpened = 0
    var focusOpens = true
    var automationOpened = 0

    func openPane(for permission: Permission) {
        opened.append(permission)
    }

    func openFocus() -> Bool {
        focusOpened += 1
        return focusOpens
    }

    func openAutomationPane() {
        automationOpened += 1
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
        systemSettings: FakeSystemSettings = FakeSystemSettings(),
        restarter: FakeRestarter? = nil,
        accessibilityRestarter: FakeRestarter? = nil
    ) -> PermissionsModel {
        PermissionsModel(
            checker: checker, requester: requester, systemSettings: systemSettings, store: store, restarter: restarter,
            accessibilityRestarter: accessibilityRestarter)
    }
}

extension LoginItemModel {
    static func fake(_ item: FakeLoginItem = FakeLoginItem()) -> LoginItemModel {
        LoginItemModel(item: item)
    }
}

/// NookBarScanner for tests: each scan takes the next of `replies`, the last one again once only one is left; with
/// none, it fails. It keeps the targets of each scan.
final class FakeScanner: ScannerConnecting, @unchecked Sendable {
    struct Failure: Error {}

    var replies: [Result<MenuBarScan, any Error>]
    private(set) var scans: [[ScanTarget]] = []

    init(_ replies: [Result<MenuBarScan, any Error>] = []) {
        self.replies = replies
    }

    func version() async throws -> String { "1.0 (1)" }

    func scan(_ targets: [ScanTarget]) async throws -> MenuBarScan {
        scans.append(targets)
        guard !replies.isEmpty else { throw Failure() }
        return try (replies.count > 1 ? replies.removeFirst() : replies[0]).get()
    }
}

/// The apps a scan asks about. `targetBundles` is the set the adapter keeps, so it counts no look; changing `targets`
/// stands for a change to the list of running apps, which the adapter hears of.
class FakeRunningApps: RunningAppsListing {
    var targets: [ScanTarget]
    /// How many times `scanTargets()` looked at the running apps.
    private(set) var looks = 0

    init(_ targets: [ScanTarget] = MenuBarFixture.targets) {
        self.targets = targets
    }

    func scanTargets() -> [ScanTarget] {
        looks += 1
        return targets
    }

    var targetBundles: Set<String> {
        Set(targets.compactMap(\.bundleIdentifier))
    }
}

/// Whether the main display's menu bar is on screen.
final class FakeMenuBarWindows: MenuBarWindowChecking {
    var mainMenuBarOnScreen = true
    var isMenuOpen = false
    /// What `ZonesController` reads for Mission Control (`DragGuard.missionControlOpen` in the app).
    var missionControlOpen = false
    /// Answers given one per read before `missionControlOpen`, so that a test knows which look saw what.
    var missionControlAnswers: [Bool] = []

    func readMissionControl() -> Bool {
        missionControlAnswers.isEmpty ? missionControlOpen : missionControlAnswers.removeFirst()
    }
}

/// A clock that each sleep moves forward, so that a 25 s settle scan comes at once.
final class FakeTime: @unchecked Sendable {
    private(set) var instant = ContinuousClock.now
    private(set) var sleeps: [Duration] = []

    func now() -> ContinuousClock.Instant { instant }

    func sleep(_ duration: Duration) async throws {
        sleeps.append(duration)
        try Task.checkCancellation()
        await Task.yield()
        try Task.checkCancellation()
        instant = instant.advanced(by: duration)
    }
}

/// A reading of a menu bar like this Mac's: NookBar's icon, two named apps, a system item and an app with two unnamed
/// items.
enum MenuBarFixture {
    static let targets = [
        ScanTarget(processIdentifier: 1, bundleIdentifier: "com.lucasvu-labs.nookbar", name: "NookBar"),
        ScanTarget(processIdentifier: 2, bundleIdentifier: "com.example.notes", name: "Example Notes"),
        ScanTarget(processIdentifier: 3, bundleIdentifier: "com.apple.MenuBarAgent", name: "MenuBarAgent"),
        ScanTarget(processIdentifier: 4, bundleIdentifier: "com.example.stats", name: "Example Stats"),
    ]

    static func item(_ target: Int, x: Double, identifier: String? = nil, title: String? = nil) -> ScannedItem {
        ScannedItem(
            reading: ItemReading(
                bundleIdentifier: targets[target].bundleIdentifier, identifier: identifier, title: title,
                frame: ScreenRect(x: x, y: 3.5, width: 24, height: 24)),
            appName: targets[target].name)
    }

    /// Every item named: NookBar's dividers and icon, Notes, Stats' CPU and Memory, and a system item.
    static let named = MenuBarScan(
        trusted: true,
        apps: targets.map { AppScan(target: $0, outcome: .read) },
        items: [
            item(0, x: 960, identifier: ControlItem.alwaysHiddenDivider.identifier),
            item(0, x: 980, identifier: ControlItem.hiddenDivider.identifier),
            item(0, x: 1000, identifier: ControlItem.icon.identifier),
            item(1, x: 1040),
            item(3, x: 1080, title: "CPU"),
            item(3, x: 1120, title: "Memory"),
            item(2, x: 1160),
        ],
        duration: .milliseconds(40))

    /// The same bar with Stats' two items unnamed.
    static let unnamed = MenuBarScan(
        trusted: true,
        apps: targets.map { AppScan(target: $0, outcome: .read) },
        items: [
            item(0, x: 960, identifier: ControlItem.alwaysHiddenDivider.identifier),
            item(0, x: 980, identifier: ControlItem.hiddenDivider.identifier),
            item(0, x: 1000, identifier: ControlItem.icon.identifier),
            item(1, x: 1040),
            item(3, x: 1080),
            item(3, x: 1120),
            item(2, x: 1160),
        ],
        duration: .milliseconds(40))

    /// NookBar's items with Hidden collapsed, Control Center's clock as macOS 26 lists it, and one named app.
    static var collapsedWithClock: MenuBarScan {
        let controlCenter = ScanTarget(
            processIdentifier: 5, bundleIdentifier: "com.apple.controlcenter", name: "Control Center")
        func control(_ control: ControlItem, x: Double) -> ScannedItem {
            item(0, x: x, identifier: control.identifier)
        }
        return MenuBarScan(
            trusted: true,
            apps: (targets + [controlCenter]).map { AppScan(target: $0, outcome: .read) },
            items: [
                control(.alwaysHiddenDivider, x: 900), control(.hiddenDivider, x: 920),
                control(.hiddenExtension, x: 940), control(.icon, x: 1000),
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.clock",
                        frame: ScreenRect(x: 1080, y: 3.5, width: 60, height: 24)),
                    appName: "Control Center"),
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.controlcenter",
                        frame: ScreenRect(x: 1160, y: 3.5, width: 24, height: 24)),
                    appName: "Control Center"),
                item(1, x: 1040),
            ],
            duration: .milliseconds(40))
    }

    static let untrusted = MenuBarScan(
        trusted: false, apps: targets.map { AppScan(target: $0, outcome: .notTrusted) }, items: [])
}

extension MenuBarModel {
    static func fake(
        scanner: FakeScanner = FakeScanner([.success(MenuBarFixture.named)]),
        apps: FakeRunningApps = FakeRunningApps(),
        windows: FakeMenuBarWindows = FakeMenuBarWindows(),
        permissions: PermissionsModel = .fake(),
        time: FakeTime = FakeTime(),
        recordingPaused: Bool = false,
        zonesShown: @escaping () -> Bool = { true }
    ) -> MenuBarModel {
        MenuBarModel(
            scanner: scanner, apps: apps, windows: windows, permissions: permissions, now: { time.now() },
            date: { Date(timeIntervalSince1970: 1_800_000_000) }, sleep: { try await time.sleep($0) },
            recordingPaused: { recordingPaused }, zonesShown: zonesShown)
    }
}
