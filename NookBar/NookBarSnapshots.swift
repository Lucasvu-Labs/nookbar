#if DEBUG
    import AppKit
    import NookBarCore
    import NookBarUI

    /// `make snapshots` (Debug builds only): started with `-NookBarSnapshots <folder>`, NookBar draws its windows there:
    /// Settings' General, Permissions and About in light and dark, the reset and restart questions, the restart note,
    /// About naming a set-aside data file, Permissions with one permission granted and one turned off, Open at login
    /// on, waiting for approval and failing, the welcome window's four steps, and Menu Bar read, not allowed, stale,
    /// partial, reading and not answering, and Permissions naming NookBarScanner, each as a PNG with its text. It
    /// writes its menus' items as text and quits. It adds no status item, skips the single-copy check, opens no data
    /// folder, asks macOS for nothing and writes none of NookBar's defaults: its stores are in memory, and the
    /// adapters behind About, Permissions and Open at login do nothing.
    enum NookBarSnapshots {
        static let folder = UserDefaults.standard.string(forKey: "NookBarSnapshots")

        static func run(in path: String) async {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            var failed: [String] = []
            func write(_ data: Data?, as name: String) {
                do {
                    try (data ?? Data()).write(to: folder.appending(path: name))
                    if data == nil { failed.append(name) } else { print("snapshot \(name)") }
                } catch {
                    failed.append(name)
                }
            }
            func write(_ picture: Snapshots.Picture, as name: String) {
                write(picture.png, as: name + ".png")
                write(Data(picture.text.utf8), as: name + ".txt")
            }

            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Snapshots.capture = { await SnapshotCapture.png(of: $0) }
            let shown = Bundle.main.preferredLocalizations.first ?? "en"
            let language = LanguageModel(
                store: MemoryLanguageStore([shown]),
                restarter: NoRestart(),
                shipped: Bundle.main.localizations.filter { $0 != "Base" }
            )
            let store = MemorySettingsStore()
            let modelPermissions = permissions(store: store)
            let model = SettingsModel(
                store: store, language: language, about: about(), permissions: modelPermissions,
                loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar(permissions: modelPermissions))
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .aqua),
                as: "settings-general-light")
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .darkAqua),
                as: "settings-general-dark")
            write(
                await Snapshots.settingsWindow(model: model, section: .about, appearance: .aqua),
                as: "settings-about-light")
            write(
                await Snapshots.settingsWindow(model: model, section: .about, appearance: .darkAqua),
                as: "settings-about-dark")
            model.permissions.refresh()
            write(
                await Snapshots.settingsWindow(model: model, section: .permissions, appearance: .aqua),
                as: "settings-permissions-light")
            write(
                await Snapshots.settingsWindow(model: model, section: .permissions, appearance: .darkAqua),
                as: "settings-permissions-dark")
            // Accessibility granted, Screen Recording turned off after it was granted, both paths shown.
            var turnedOff = NookBarSettings.defaults
            turnedOff.permissions[.screenRecording].seenGranted = true
            let states = settingsModel(
                language: language, store: MemorySettingsStore(turnedOff), granted: [.accessibility])
            states.permissions.refresh()
            states.permissions.openSystemSettings(.accessibility)
            states.permissions.openSystemSettings(.screenRecording)
            write(
                await Snapshots.settingsWindow(model: states, section: .permissions, appearance: .aqua),
                as: "settings-permissions-states")
            for (name, item) in [
                ("on", MemoryLoginItem(.enabled)), ("approval", MemoryLoginItem(.requiresApproval)),
                ("error", MemoryLoginItem(failure: NSError(domain: "SMAppServiceErrorDomain", code: 3))),
            ] {
                let login = settingsModel(language: language, store: MemorySettingsStore(), loginItem: item)
                login.loginItem.refresh()
                if name == "error" {
                    login.loginItem.set(true)
                }
                write(
                    await Snapshots.settingsWindow(model: login, section: .general, appearance: .aqua),
                    as: "settings-general-login-\(name)")
            }
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let read = await menuBarSettings(language: language, replies: [MenuBarSample.scan])
                write(
                    await Snapshots.settingsWindow(model: read, section: .menuBar, appearance: appearance),
                    as: "settings-menu-bar-\(name)")
            }
            let notAllowed = await menuBarSettings(language: language, granted: [], replies: [MenuBarSample.scan])
            write(
                await Snapshots.settingsWindow(model: notAllowed, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-not-allowed")
            let stale = await menuBarSettings(language: language, replies: [MenuBarSample.scan, nil], scans: 2)
            write(
                await Snapshots.settingsWindow(model: stale, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-stale")
            let partial = await menuBarSettings(language: language, replies: [MenuBarSample.partial])
            write(
                await Snapshots.settingsWindow(model: partial, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-partial")
            let reading = await menuBarSettings(language: language, replies: [MenuBarSample.scan], scans: 0)
            write(
                await Snapshots.settingsWindow(model: reading, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-reading")
            let silent = await menuBarSettings(language: language, replies: [nil])
            write(
                await Snapshots.settingsWindow(model: silent, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-not-answering")
            let scannerOff = await menuBarSettings(language: language, replies: [MenuBarSample.untrusted])
            write(
                await Snapshots.settingsWindow(model: scannerOff, section: .permissions, appearance: .aqua),
                as: "settings-permissions-scanner")
            let welcomeStore = MemorySettingsStore()
            let welcome = WelcomeModel(
                store: welcomeStore, permissions: permissions(store: welcomeStore),
                loginItem: LoginItemModel(item: MemoryLoginItem()))
            let icon = NSImage(named: "MenuBarIcon")
            for step in WelcomeStep.allCases {
                write(
                    await Snapshots.welcomeWindow(model: welcome, icon: icon, step: step, appearance: .aqua),
                    as: "welcome-\(step.number)-\(step.rawValue)")
            }
            write(
                await Snapshots.welcomeWindow(model: welcome, icon: icon, step: .permissions, appearance: .darkAqua),
                as: "welcome-2-permissions-dark")
            write(await Snapshots.resetQuestion(model: model), as: "settings-reset-question")
            write(await Snapshots.restartQuestion(model: model, choosing: .system), as: "settings-restart-question")
            language.restartLater()
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .aqua),
                as: "settings-general-restart")
            let noticeStore = MemorySettingsStore()
            let noticePermissions = permissions(store: noticeStore)
            let notice = SettingsModel(
                store: noticeStore,
                language: language,
                about: about(
                    setAside: SetAsideNotice(file: "settings.json", copy: "settings.unreadable-20261107-101500.json")),
                permissions: noticePermissions,
                loginItem: LoginItemModel(item: MemoryLoginItem()),
                menuBar: menuBar(permissions: noticePermissions)
            )
            write(
                await Snapshots.settingsWindow(model: notice, section: .about, appearance: .aqua),
                as: "settings-about-notice")
            write(
                Data(Snapshots.describe(StatusItemController.makeMenu(openSettings: {}, quit: {})).utf8),
                as: "status-menu.txt")
            write(Data(Snapshots.describe(MainMenu.make(openSettings: {})).utf8), as: "main-menu.txt")
            if !failed.isEmpty {
                print("snapshots failed: \(failed.joined(separator: ", "))")
            }
            exit(failed.isEmpty ? 0 : 1)
        }
    }

    /// About with nothing behind it: no pasteboard, no data folder, no log.
    @MainActor
    private func about(setAside: SetAsideNotice? = nil) -> AboutModel {
        AboutModel(
            version: "0.1 (1)",
            setAside: setAside,
            diagnostics: { "" },
            copier: NoCopy(),
            dataFolder: NoDataFolder(newestSetAside: setAside?.copy),
            logs: NoLogs()
        )
    }

    /// A Settings window's model with nothing behind it.
    @MainActor
    private func settingsModel(
        language: LanguageModel, store: any SettingsStoring, granted: Set<Permission> = [],
        loginItem: MemoryLoginItem = MemoryLoginItem()
    ) -> SettingsModel {
        let access = permissions(store: store, granted: granted)
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: loginItem), menuBar: menuBar(permissions: access))
    }

    /// Settings › Menu Bar with nothing behind it: its scanner answers the scans in turn with `replies`, failing for
    /// nil, the last one again once only one is left.
    @MainActor
    private func menuBar(permissions: PermissionsModel, replies: [MenuBarScan?] = [MenuBarSample.scan]) -> MenuBarModel
    {
        MenuBarModel(
            scanner: MemoryScanner(replies: replies), apps: MemoryApps(), windows: MemoryWindows(),
            permissions: permissions, date: { Date().addingTimeInterval(-3) })
    }

    /// Settings whose menu bar has made `scans` Read Again scans with `replies`, Accessibility granted to NookBar as
    /// `granted` says, and nothing asked or opened.
    @MainActor
    private func menuBarSettings(
        language: LanguageModel, granted: Set<Permission> = [.accessibility], replies: [MenuBarScan?], scans: Int = 1
    ) async -> SettingsModel {
        let store = MemorySettingsStore()
        let access = permissions(store: store, granted: granted)
        access.refresh()
        let menuBar = menuBar(permissions: access, replies: replies)
        var answers = 0
        menuBar.onScan = { _, _, _, _ in answers += 1 }
        menuBar.onNotAnswering = { _, _ in answers += 1 }
        for _ in 0..<scans {
            let before = answers
            menuBar.readAgain()
            for _ in 0..<200 where answers == before {
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar)
    }

    /// A menu bar like a Mac's, with no real app in it: NookBar's icon, apps named by their bundles, an app with two
    /// named items, one with two unnamed items, and two system items.
    private enum MenuBarSample {
        static let targets = [
            ScanTarget(processIdentifier: 1, bundleIdentifier: "com.lucasvu-labs.nookbar", name: "NookBar"),
            ScanTarget(processIdentifier: 2, bundleIdentifier: "com.example.notes", name: "Example Notes"),
            ScanTarget(processIdentifier: 3, bundleIdentifier: "com.example.weather", name: "Example Weather"),
            ScanTarget(processIdentifier: 4, bundleIdentifier: "com.example.stats", name: "Example Stats"),
            ScanTarget(processIdentifier: 5, bundleIdentifier: "com.example.tools", name: "Example Tools"),
            ScanTarget(processIdentifier: 6, bundleIdentifier: "com.apple.MenuBarAgent", name: "MenuBarAgent"),
            ScanTarget(processIdentifier: 7, bundleIdentifier: "com.example.finder", name: "Example Finder"),
        ]

        static func item(_ target: Int, x: Double, identifier: String? = nil, title: String? = nil) -> ScannedItem {
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: targets[target].bundleIdentifier, identifier: identifier, title: title,
                    frame: ScreenRect(x: x, y: 3.5, width: 24, height: 24)),
                appName: targets[target].name)
        }

        static let scan = MenuBarScan(
            trusted: true,
            apps: targets.enumerated().map { index, target in
                AppScan(target: target, outcome: index == 6 ? .noExtrasBar : .read)
            },
            items: [
                item(4, x: 1820), item(4, x: 1850),
                item(0, x: 1900, identifier: ControlItem.icon.identifier),
                item(1, x: 1930), item(2, x: 1960),
                item(3, x: 1990, title: "CPU"), item(3, x: 2020, title: "Memory"),
                item(5, x: 2380), item(5, x: 2420),
            ],
            duration: .milliseconds(38))

        /// The same bar, with one app that did not answer in time.
        static let partial = MenuBarScan(
            trusted: true,
            apps: scan.apps.map { app in
                AppScan(target: app.target, outcome: app.target.processIdentifier == 7 ? .timedOut : app.outcome)
            },
            items: scan.items, duration: .milliseconds(612))

        /// NookBarScanner not trusted while NookBar's own check is.
        static let untrusted = MenuBarScan(
            trusted: false, apps: targets.map { AppScan(target: $0, outcome: .notTrusted) }, items: [])
    }

    private final class MemoryScanner: ScannerConnecting, @unchecked Sendable {
        struct Failure: Error {}
        var replies: [MenuBarScan?]

        init(replies: [MenuBarScan?]) {
            self.replies = replies
        }

        func version() async throws -> String { "0.1 (1)" }

        func scan(_ targets: [ScanTarget]) async throws -> MenuBarScan {
            let reply = replies.count > 1 ? replies.removeFirst() : replies.first ?? nil
            guard let reply else { throw Failure() }
            return reply
        }
    }

    private struct MemoryApps: RunningAppsListing {
        func scanTargets() -> [ScanTarget] { MenuBarSample.targets }
    }

    private struct MemoryWindows: MenuBarWindowChecking {
        var mainMenuBarOnScreen = true
    }

    /// Permissions with nothing behind them: `granted` is what macOS would grant, and nothing is asked or opened.
    @MainActor
    private func permissions(store: any SettingsStoring, granted: Set<Permission> = []) -> PermissionsModel {
        let access = MemoryPermissions(granted: granted)
        return PermissionsModel(checker: access, requester: access, systemSettings: NoSystemSettings(), store: store)
    }

    private struct MemoryPermissions: PermissionChecking, PermissionRequesting {
        let granted: Set<Permission>

        func isGranted(_ permission: Permission) -> Bool { granted.contains(permission) }
        func request(_ permission: Permission) -> Bool { false }
    }

    private struct NoSystemSettings: SystemSettingsOpening {
        func openPane(for permission: Permission) {}
    }

    /// A login item in memory: its status, and the error a change throws, if any.
    private final class MemoryLoginItem: LoginItemManaging {
        var status: LoginItemStatus
        let failure: (any Error)?

        init(_ status: LoginItemStatus = .notRegistered, failure: (any Error)? = nil) {
            self.status = status
            self.failure = failure
        }

        func register() throws {
            if let failure { throw failure }
            status = .enabled
        }

        func unregister() throws {
            if let failure { throw failure }
            status = .notRegistered
        }

        func openSystemSettings() {}
    }

    private final class MemorySettingsStore: SettingsStoring {
        var settings: NookBarSettings

        init(_ settings: NookBarSettings = .defaults) {
            self.settings = settings
        }

        func update(_ settings: NookBarSettings) {
            self.settings = settings
        }

        func flush() {}
    }

    private struct NoCopy: TextCopying {
        func copy(_ text: String) {}
    }

    private struct NoDataFolder: DataFolderShowing {
        let newestSetAside: String?

        func open() throws {}
        func revealNewestSetAside() {}
    }

    private struct NoLogs: LogExporting {
        func exportLastHour(to url: URL) throws -> Int { 0 }
    }

    private final class MemoryLanguageStore: LanguagePreferenceStoring {
        var appleLanguages: [String]?

        init(_ appleLanguages: [String]?) {
            self.appleLanguages = appleLanguages
        }
    }

    private struct NoRestart: AppRestarting {
        func restart() {}
    }
#endif
