#if DEBUG
    import AppKit
    import NookBarCore
    import NookBarUI

    /// `make snapshots` (Debug builds only): started with `-NookBarSnapshots <folder>`, NookBar draws its windows there:
    /// Settings' General, Permissions and About in light and dark, the reset and restart questions, the restart note,
    /// About naming a set-aside data file, Permissions with one permission granted and one turned off, Open at login
    /// on, waiting for approval and failing, and the welcome window's four steps, each as a PNG with its text. It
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
            let model = SettingsModel(
                store: store, language: language, about: about(), permissions: permissions(store: store),
                loginItem: LoginItemModel(item: MemoryLoginItem()))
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
            let notice = SettingsModel(
                store: noticeStore,
                language: language,
                about: about(
                    setAside: SetAsideNotice(file: "settings.json", copy: "settings.unreadable-20261107-101500.json")),
                permissions: permissions(store: noticeStore),
                loginItem: LoginItemModel(item: MemoryLoginItem())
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
        SettingsModel(
            store: store, language: language, about: about(), permissions: permissions(store: store, granted: granted),
            loginItem: LoginItemModel(item: loginItem))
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
