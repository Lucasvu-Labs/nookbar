import AppKit
import NookBarCore
import NookBarPlatform
import NookBarStorage
import NookBarUI
import os

/// The composition root: the only place that wires NookBarPlatform's and NookBarStorage's adapters into NookBarUI.
final class NookBarRuntime {
    private static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.lucasvu-labs.nookbar"

    /// Debug builds started with `-NookBarSecondCopy YES` (`make run-fresh SECOND=1`), for `make snapshots` or for
    /// `make probes` skip the check; Release builds never read these arguments (ADR-WS-2026-10-23-001).
    static func handOverIfAnotherCopyRuns() {
        #if DEBUG
            if UserDefaults.standard.bool(forKey: "NookBarSecondCopy") || NookBarSnapshots.folder != nil
                || NookBarProbes.isRequested
            {
                return
            }
        #endif
        SingleCopyLaunch.handOverIfAnotherCopyRuns(bundleIdentifier: bundleIdentifier)
    }

    #if DEBUG || NOOKBAR_MEASURE
        /// The data folder `make smoke` and `make measure` give a Debug or measure build, so that they never touch the
        /// real one. The shipped Release build has no such argument (ADR-FURL-2026-11-06-002).
        private static let dataFolderArgument = UserDefaults.standard.string(forKey: "NookBarDataFolder")
    #endif

    /// `~/Library/Application Support/<bundle ID>`, or the folder a Debug or measure build was given.
    static var dataFolder: URL {
        #if DEBUG || NOOKBAR_MEASURE
            if let dataFolderArgument {
                return URL(fileURLWithPath: dataFolderArgument, isDirectory: true)
            }
        #endif
        return URL.applicationSupportDirectory.appending(path: bundleIdentifier, directoryHint: .isDirectory)
    }

    #if DEBUG || NOOKBAR_MEASURE
        /// `-NookBarOnboarding show` or `skip` (ONB-04): the welcome window for this launch only, as `make smoke` and
        /// `make measure` ask for it, without writing anything. The shipped Release build has no such argument.
        private static let welcomeOverride = UserDefaults.standard.string(forKey: "NookBarOnboarding").flatMap(
            WelcomeState.Override.init(rawValue:))
    #else
        private static let welcomeOverride: WelcomeState.Override? = nil
    #endif

    /// The arguments a restarted copy gets: the data folder a Debug build was given, so that Restart Now in `make smoke`
    /// stays in its folder. Only a Debug build passes it on (ADR-FURL-2026-11-06-002); `make measure` never restarts.
    private static var restartArguments: [String] {
        #if DEBUG
            if let dataFolderArgument {
                return ["-NookBarDataFolder", dataFolderArgument]
            }
        #endif
        return []
    }

    private let settings: SettingsWindowController
    private let statusItem: StatusItemController
    private let scanner: ScannerClient
    private let runningApps: RunningApps
    private let menuBar: MenuBarModel
    private let session: SessionMarker
    private let settingsFile: SettingsFile
    private let diagnostics: DiagnosticsSource
    private let welcome: WelcomeWindowController
    private var reopenRequests: ReopenRequests?
    private var termination: TerminationSignal?
    private var activation: AppActivation?
    private var displayChanges: (any NSObjectProtocol)?

    init() {
        let launch = NookBarLog.signposter.beginInterval("Launch")
        let store = DataStore(folder: Self.dataFolder)
        Self.open(store)
        session = SessionMarker(folder: store.folder)
        settingsFile = SettingsFile(store: store) { error in
            NookBarLog.app.error("Could not save the settings: \(NookBarLog.describe(error), privacy: .public)")
        }
        let previousSession = Self.begin(session)

        let language = LanguageModel(
            store: DefaultsLanguageStore(defaults: .standard, domain: Self.bundleIdentifier),
            restarter: AppRestarter(arguments: Self.restartArguments),
            shipped: Bundle.main.localizations.filter { $0 != "Base" }
        )
        // Permissions are read with checks that never prompt, and asked for only on Allow… (ADR-FURL-2026-11-07-001).
        let permissionsAccess = SystemPermissions()
        let permissions = PermissionsModel(
            checker: permissionsAccess, requester: permissionsAccess, systemSettings: SystemSettingsPanes(),
            store: settingsFile)
        permissions.onChange = { permission, state in
            NookBarLog.app.notice(
                "Permission \(permission.rawValue, privacy: .public) is \(state.rawValue, privacy: .public)")
        }
        let loginItem = LoginItemModel(item: MainAppLoginItem())
        loginItem.onRead = { status in
            NookBarLog.app.notice("Open at login status: \(status.rawValue, privacy: .public)")
        }
        // Other apps' items are read only in NookBarScanner, on events and never on a timer (SCAN-01, SCAN-08).
        let scanner = ScannerClient()
        self.scanner = scanner
        let runningApps = RunningApps()
        self.runningApps = runningApps
        let menuBar = MenuBarModel(
            scanner: scanner, apps: runningApps, windows: MenuBarWindows(), permissions: permissions)
        self.menuBar = menuBar
        runningApps.onChange = { launched in menuBar.note(.appsChanged(launched: launched)) }
        permissions.onAccessibilityGranted = { menuBar.note(.accessibilityGranted) }
        menuBar.onScan = { trigger, reading, onScreen, decision in
            let scanLine = reading.logLine(trigger: trigger, mainMenuBarOnScreen: onScreen, decision: decision)
            NookBarLog.scanner.notice("\(scanLine, privacy: .public)")
        }
        menuBar.onNotAnswering = { trigger, error in
            NookBarLog.scanner.error(
                "NookBarScanner is not answering a scan (\(trigger.rawValue, privacy: .public)): \(NookBarLog.describe(error), privacy: .public)"
            )
        }
        menuBar.onPause = {
            NookBarLog.scanner.notice(
                "Stopped scanning on its own after 3 failed scans, until Read Again, a display change or an app opening"
            )
        }
        let diagnostics = DiagnosticsSource(
            store: store, settingsFile: settingsFile, language: language, previousSession: previousSession,
            permissions: permissions, loginItem: loginItem, menuBar: menuBar)
        self.diagnostics = diagnostics
        let notice = settingsFile.setAside.map { SetAsideNotice(file: $0.file.fileName, copy: $0.name) }
        if notice != nil {
            NookBarLog.app.notice("settings.json could not be read and was set aside; started with defaults")
        }
        let about = AboutModel(
            version: Self.version,
            setAside: notice,
            diagnostics: { DiagnosticsReport.text(diagnostics.facts()) },
            copier: Pasteboard(),
            dataFolder: FinderDataFolder(
                folder: store.folder,
                prepare: { _ = try store.prepare() },
                setAsideCopies: { store.setAsideCopies().map(\.name) }
            ),
            logs: LogExporter()
        )
        let settings = SettingsWindowController(
            model: SettingsModel(
                store: settingsFile, language: language, about: about, permissions: permissions, loginItem: loginItem,
                menuBar: menuBar))
        self.settings = settings
        let welcomeModel = WelcomeModel(store: settingsFile, permissions: permissions, loginItem: loginItem)
        welcomeModel.onOpenSettings = { settings.show(section: .general) }
        let welcome = WelcomeWindowController(model: welcomeModel, icon: NSImage(named: "MenuBarIcon"))
        self.welcome = welcome
        about.onShowWelcome = { welcome.show(at: .about) }
        NSApplication.shared.mainMenu = MainMenu.make { settings.show() }
        statusItem = StatusItemController(
            image: NSImage(named: "MenuBarIcon"),
            openSettings: { settings.show() },
            quit: { NSApplication.shared.terminate(nil) }
        )
        NookBarLog.signposter.endInterval("Launch", launch)
        // `make measure` reads the time from process start to here (PERF-04).
        let launched = SingleCopyLaunch.startTime(of: getpid()).map { Int(Date().timeIntervalSince($0) * 1000) } ?? -1
        NookBarLog.app.notice("Added the status item \(launched) ms after the process started")
        permissions.refresh()
        // ONB-01: until the welcome is done, it opens at its step once the status item is there.
        if let step = settingsFile.settings.welcome.stepToShow(override: Self.welcomeOverride) {
            welcome.show(at: step)
            NookBarLog.app.notice("Showed the welcome window at step \(step.number) of \(WelcomeStep.allCases.count)")
        }
        reopenRequests = ReopenRequests(bundleIdentifier: Self.bundleIdentifier) {
            settings.show()
            // ONB-02: the welcome window stays as it was.
            if welcome.isShowing {
                NookBarLog.app.notice(
                    "Another copy asked for Settings; opened Settings; the welcome window stays open at step \(welcome.step.number)"
                )
            } else {
                NookBarLog.app.notice("Another copy asked for Settings; opened Settings")
            }
        }
        // PERM-03, PERM-08, LOGIN-01: read again when the user comes back to NookBar, as from System Settings, and ask
        // NookBarScanner again while it said it is not trusted and NookBar's own check says granted (R9).
        activation = AppActivation {
            permissions.refreshAfterActivation()
            loginItem.refresh()
        }
        termination = TerminationSignal {
            NookBarLog.app.notice("Received SIGTERM; quitting")
            NSApplication.shared.terminate(nil)
        }
        displayChanges = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { menuBar.note(.displaysChanged) }
        }
        // The first scan follows the version handshake, off the launch path (PERF-04).
        Task {
            await logScannerVersion()
            menuBar.note(.launch)
        }
        #if DEBUG
            Self.logRedactionCheck()
            // `make smoke`: Restart Now, as Settings › General › Language offers it, once launching has finished.
            if UserDefaults.standard.bool(forKey: "NookBarRestartAfterLaunch") {
                Task { language.restartNow() }
            }
        #endif
    }

    func openSettings() {
        settings.show()
    }

    func stop() {
        settingsFile.flush()
        session.end()
        statusItem.remove()
        NookBarLog.app.notice("Removed the status item; quitting")
    }

    #if DEBUG
        /// `make smoke` (DIAG-04): logs a public marker, a private canary and a private control string. The log must
        /// show the marker and hide the canary; when it shows the control too, this Mac logs private data. With
        /// `-NookBarLogCanaryPublic YES` the canary goes out in public, as a mistake would, so that smoke fails.
        private static func logRedactionCheck() {
            let arguments = UserDefaults.standard
            guard let marker = arguments.string(forKey: "NookBarLogMarker"),
                let canary = arguments.string(forKey: "NookBarLogCanary"),
                let control = arguments.string(forKey: "NookBarLogControl")
            else { return }
            if arguments.bool(forKey: "NookBarLogCanaryPublic") {
                NookBarLog.app.notice(
                    "Log redaction check \(marker, privacy: .public): \(canary, privacy: .public) \(control, privacy: .private)"
                )
            } else {
                NookBarLog.app.notice(
                    "Log redaction check \(marker, privacy: .public): \(canary, privacy: .private) \(control, privacy: .private)"
                )
            }
        }
    #endif

    /// Prepares the data folder and logs what it took, in counts: never a path (DATA-04).
    private static func open(_ store: DataStore) {
        do {
            let report = try store.prepare()
            NookBarLog.app.notice(
                """
                Opened the data folder: created \(report.createdFolder), \(report.repairedModes) modes repaired, \
                \(report.removedTemporaryFiles) temporary files removed, \(report.movedToDraft.count) draft files \
                set aside, \(report.blocked.count) kinds blocked
                """)
        } catch {
            NookBarLog.app.error("Could not open the data folder: \(NookBarLog.describe(error), privacy: .public)")
        }
    }

    /// Writes `session.lock` and logs when the session before ended without removing it (DATA-06).
    private static func begin(_ session: SessionMarker) -> PreviousSession {
        let pid = getpid()
        guard let started = SingleCopyLaunch.startTime(of: pid) else { return .clean }
        do {
            let previous = try session.begin(
                SessionRecord(processIdentifier: pid, startTime: started), startTime: SingleCopyLaunch.startTime(of:))
            if previous == .endedAbnormally {
                NookBarLog.app.notice("Started after an unclean session: the previous session ended abnormally")
            }
            return previous
        } catch {
            NookBarLog.app.error("Could not write session.lock: \(NookBarLog.describe(error), privacy: .public)")
            return .clean
        }
    }

    private func logScannerVersion() async {
        let start = ContinuousClock.now
        do {
            let version = try await scanner.version()
            diagnostics.scanner = .answered(milliseconds: Int(start.duration(to: .now) / .milliseconds(1)))
            NookBarLog.scanner.notice("NookBarScanner \(version, privacy: .public) answered")
        } catch {
            diagnostics.scanner = .notAnswering
            NookBarLog.scanner.error("NookBarScanner did not answer: \(NookBarLog.describe(error), privacy: .public)")
        }
    }

    /// `CFBundleShortVersionString (CFBundleVersion)`, such as `0.1 (7)`.
    private static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

/// What Copy Diagnostics reports (DIAG-01), gathered when it is pressed.
private final class DiagnosticsSource {
    private let store: DataStore
    private let settingsFile: SettingsFile
    private let language: LanguageModel
    private let previousSession: PreviousSession
    private let permissions: PermissionsModel
    private let loginItem: LoginItemModel
    private let menuBar: MenuBarModel
    var scanner: ScannerHealth = .notAsked

    init(
        store: DataStore, settingsFile: SettingsFile, language: LanguageModel, previousSession: PreviousSession,
        permissions: PermissionsModel, loginItem: LoginItemModel, menuBar: MenuBarModel
    ) {
        self.store = store
        self.settingsFile = settingsFile
        self.language = language
        self.previousSession = previousSession
        self.permissions = permissions
        self.loginItem = loginItem
        self.menuBar = menuBar
    }

    func facts() -> DiagnosticsFacts {
        let info = Bundle.main.infoDictionary ?? [:]
        let displays = SystemFacts.displays()
        let choice =
            switch language.selection {
            case .system: "system"
            case .language(let code): code
            }
        return DiagnosticsFacts(
            appVersion: info["CFBundleShortVersionString"] as? String ?? "?",
            appBuild: info["CFBundleVersion"] as? String ?? "?",
            macOSVersion: SystemFacts.macOSVersion(),
            architecture: SystemFacts.architecture(),
            interfaceLanguage: Bundle.main.preferredLocalizations.first ?? "en",
            languageChoice: choice,
            scanner: scanner,
            displays: displays.count,
            notch: displays.notch,
            settings: settingsFile.settings,
            previousSession: previousSession,
            setAsideFiles: store.setAsideCopies().count,
            permissions: permissions.states,
            loginItem: loginItem.status,
            menuBar: MenuBarDiagnostics(
                reading: menuBar.reading, decision: menuBar.decision,
                scannerAnswering: menuBar.scannerState != .notAnswering, scannerTrust: permissions.scannerTrust)
        )
    }
}
