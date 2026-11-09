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

    /// The suffix of the status items' autosave names; the shipped Release build has none. A Debug or measure build on a
    /// data folder it was given, as `make smoke`, `make measure` and `make run-fresh` start it, adds `Test` and a hash of
    /// that folder, so that its items never take a place macOS remembers for NookBar's (INV5), and each test folder
    /// starts from no remembered place: macOS keeps a name's place for the login session, and once two copies with the
    /// same names had split the pairs, every later copy made them split (finding 19). The copy `-NookBarSecondCopy YES`
    /// starts next to another adds `Second` as well, so that two copies never share names.
    private static var nameSuffix: String {
        #if DEBUG || NOOKBAR_MEASURE
            var suffix = ""
            if let dataFolderArgument {
                // FNV-1a: the same folder gives the same names in every copy, which `hashValue` would not.
                var hash: UInt32 = 2_166_136_261
                for byte in dataFolderArgument.utf8 {
                    hash = (hash ^ UInt32(byte)) &* 16_777_619
                }
                suffix = "Test" + String(hash, radix: 16)
            }
            #if DEBUG
                if UserDefaults.standard.bool(forKey: "NookBarSecondCopy") {
                    suffix += "Second"
                }
            #endif
            return suffix
        #else
            return ""
        #endif
    }

    /// `make smoke` (Debug only): `-NookBarCollapseAfterLaunch YES` collapses both zones once NookBar's items are placed
    /// and the launch scan ended, as a click would, so that SIGINT and `kill -9` meet collapsed zones.
    private static var collapseAfterLaunch: Bool {
        #if DEBUG
            UserDefaults.standard.bool(forKey: "NookBarCollapseAfterLaunch")
        #else
            false
        #endif
    }

    /// Debug and measure builds record a drag instead of posting it, and say NookBar may not post at all, so that no copy
    /// an agent, a script or Xcode starts moves another app's item (R7, INV4): only `-NookBarDrags post`, which the
    /// owner passes while watching (`make run DRAGS=post`), lets them post. The shipped Release build has no such
    /// argument and posts.
    private static var recordDrags: Bool {
        #if DEBUG || NOOKBAR_MEASURE
            DragMode(argument: UserDefaults.standard.string(forKey: "NookBarDrags")) == .record
        #else
            false
        #endif
    }

    /// The arguments a restarted copy gets: the data folder a Debug build was given, so that Restart Now in `make smoke`
    /// stays in its folder, and `-NookBarDrags post` only when this copy posts, so that a copy that records starts one
    /// that records too. Only a Debug build passes them on (ADR-FURL-2026-11-06-002); `make measure` never restarts.
    private static var restartArguments: [String] {
        var arguments: [String] = []
        #if DEBUG
            if let dataFolderArgument {
                arguments += ["-NookBarDataFolder", dataFolderArgument]
            }
            if !recordDrags {
                arguments += ["-NookBarDrags", "post"]
            }
        #endif
        return arguments
    }

    private let settings: SettingsWindowController
    private let statusItem: StatusItemController
    private let zones: ZonesController
    private let scanner: ScannerClient
    private let runningApps: RunningApps
    private let menuBar: MenuBarModel
    private let layout: LayoutController
    private let dragGuard: DragGuard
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
        let windows = MenuBarWindows()
        // The zones and the layout are made further down; until then every zone shows, as every launch starts
        // (HIDE-17), and nothing arranges.
        var zonesForReadings: ZonesController?
        var layoutForReadings: LayoutController?
        let menuBar = MenuBarModel(
            scanner: scanner, apps: runningApps, windows: windows, permissions: permissions,
            recordingPaused: { [settingsFile] in settingsFile.settings.layoutUnsettled },
            zonesShown: { zonesForReadings?.everyZoneShown ?? true },
            isArranging: { layoutForReadings?.isArranging ?? false })
        self.menuBar = menuBar
        runningApps.onChange = { launched in menuBar.note(.appsChanged(launched: launched)) }
        permissions.onAccessibilityGranted = { menuBar.note(.accessibilityGranted) }

        // The icon first, then the zones it closes (R1): Settings… on the icon's menu opens the window made below, and
        // while Accessibility is missing the menu starts with Allow Accessibility…, which opens Permissions (PERM-10).
        var showSettings: ((SettingsSection?) -> Void)?
        let statusItem = StatusItemController(
            image: NSImage(named: "MenuBarIcon"),
            style: settingsFile.settings.menuBar.iconStyle,
            nameSuffix: Self.nameSuffix,
            openSettings: { showSettings?(nil) },
            quit: { NSApplication.shared.terminate(nil) },
            accessibilityMissing: { permissions.state(of: .accessibility) != .granted },
            allowAccessibility: { showSettings?(.permissions) },
            isTagged: { SyntheticEvents.isTagged($0) }
        )
        self.statusItem = statusItem
        NookBarLog.signposter.endInterval("Launch", launch)
        // `make measure` reads the time from process start to here (PERF-04).
        let launched = SingleCopyLaunch.startTime(of: getpid()).map { Int(Date().timeIntervalSince($0) * 1000) } ?? -1
        NookBarLog.app.notice("Added the status item \(launched) ms after the process started")
        let nameSuffix = Self.nameSuffix
        let zones = ZonesController(
            icon: statusItem.host,
            makeItem: { control in
                StatusBarItem(control, length: control.isExtension ? 0 : DividerLength.shown, nameSuffix: nameSuffix)
            },
            store: settingsFile,
            windows: windows,
            pointerInMenuBar: { Self.pointerInMenuBar() },
            otherDisplayWidths: { NSScreen.screens.map { Double($0.frame.width) } },
            reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
            ticker: DisplayLinkTicker(),
            uncleanStart: previousSession == .endedAbnormally,
            collapseAfterLaunch: Self.collapseAfterLaunch)
        self.zones = zones
        zonesForReadings = zones
        statusItem.onClick = { action in zones.click(action) }
        zones.onIconStyleChange = { style in statusItem.setStyle(style) }
        zones.onVisibilityChange = { visibility in
            statusItem.turn(
                expanded: visibility.isShown(.hidden),
                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
        zones.onEvent = { event in
            let zoneLine = event.logLine
            NookBarLog.zones.notice("\(zoneLine, privacy: .public)")
        }

        // The saved layout and NookBar's drags (slice 5): drags are posted only by EventDragger, tagged, with
        // Accessibility (ADR-FURL-2026-11-08-003); smoke and measure runs record them instead.
        let profilesFile = ProfilesFile(store: store) { error in
            NookBarLog.layout.error("Could not save the layout: \(NookBarLog.describe(error), privacy: .public)")
        }
        if profilesFile.setAside != nil {
            NookBarLog.layout.notice("profiles.json could not be read and was set aside; no layout is saved")
        }
        let dragGuard = DragGuard(menuBar: windows)
        self.dragGuard = dragGuard
        let dragger: any ItemDragging
        #if DEBUG || NOOKBAR_MEASURE
            if Self.recordDrags {
                dragger = RecordingDragger()
                NookBarLog.layout.notice("Drags are recorded, not posted")
            } else {
                dragger = EventDragger()
            }
        #else
            dragger = EventDragger()
        #endif
        let layout = LayoutController(
            store: profilesFile, settings: settingsFile, scanner: scanner, apps: runningApps, zones: zones,
            dragger: dragger, conditions: dragGuard, displays: { Self.displayMetrics() },
            accessibilityGranted: { permissions.state(of: .accessibility) == .granted }, recordsDrags: Self.recordDrags)
        self.layout = layout
        layoutForReadings = layout
        dragGuard.onSpaceChange = { layout.spaceChanged() }
        layout.onEvent = { event in
            let layoutLine = event.logLine
            NookBarLog.layout.notice("\(layoutLine, privacy: .public)")
        }
        layout.onArranged = { reading in menuBar.take(arranged: reading) }
        zones.onEveryZoneShown = { menuBar.note(.zonesShown) }

        menuBar.onScan = { trigger, reading, onScreen, decision in
            let scanLine = reading.logLine(trigger: trigger, mainMenuBarOnScreen: onScreen, decision: decision)
            NookBarLog.scanner.notice("\(scanLine, privacy: .public)")
            zones.noteReading(reading)
            // A run's last reading went through the layout already.
            if trigger != .arranged {
                layout.noteReading(reading, mainMenuBarOnScreen: onScreen, decision: decision)
            }
        }
        // The zones collapse back as saved only once the launch's scan has read the bar with every zone shown, or failed
        // (R8), whatever trigger carried it.
        menuBar.onLaunchScanEnded = { zones.noteLaunchScanEnded() }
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
            permissions: permissions, loginItem: loginItem, menuBar: menuBar, zones: zones, layout: layout)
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
                menuBar: menuBar, zones: zones, layout: layout))
        self.settings = settings
        showSettings = { section in settings.show(section: section) }
        let welcomeModel = WelcomeModel(store: settingsFile, permissions: permissions, loginItem: loginItem)
        welcomeModel.onOpenSettings = { settings.show(section: .general) }
        let welcome = WelcomeWindowController(model: welcomeModel, icon: NSImage(named: "MenuBarIcon"))
        self.welcome = welcome
        about.onShowWelcome = { welcome.show(at: .about) }
        NSApplication.shared.mainMenu = MainMenu.make { settings.show() }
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
        // HIDE-16: SIGTERM (`make kill`), SIGHUP and SIGINT quit the normal way, which removes NookBar's items.
        termination = TerminationSignal { signal in
            let signalName = TerminationSignal.name(of: signal)
            NookBarLog.app.notice("Received \(signalName, privacy: .public); quitting")
            NSApplication.shared.terminate(nil)
        }
        displayChanges = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                menuBar.note(.displaysChanged)
                zones.displaysChanged()
            }
        }
        // NookBar's items are placed one after another, then the version handshake, then the first scan, which so reads
        // the bar with every zone shown; all of it off the launch path (PERF-04). The zones wait through `pause`, so that
        // they come back to the main actor after each wait (2026-11-08: an injected sleep returned off it and AppKit
        // crashed).
        Task { @MainActor in
            await zones.start()
            NookBarLog.zones.notice("A menu is open at launch: \(windows.isMenuOpen)")
            await logScannerVersion()
            menuBar.note(.launch)
        }
        #if DEBUG
            Self.logRedactionCheck()
            // `make smoke`: Restart Now, as Settings › General › Language offers it, once launching has finished.
            if UserDefaults.standard.bool(forKey: "NookBarRestartAfterLaunch") {
                Task { @MainActor in language.restartNow() }
            }
        #endif
    }

    func openSettings() {
        settings.show()
    }

    /// Quitting (HIDE-16, HIDE-34): a drag under way is released, the zones the user chose are kept, `session.lock` goes,
    /// and NookBar's five items leave the menu bar, so no item stays out of view because of NookBar.
    func stop() {
        // HIDE-34: no run goes on, and a drag under way is released, before NookBar's items go.
        layout.stop()
        zones.saveState()
        settingsFile.flush()
        session.end()
        zones.removeAll()
        statusItem.remove()
        NookBarLog.app.notice("Removed NookBar's 5 status items; quitting")
    }

    /// Whether the pointer is on the menu bar of the display it is on (HIDE-04).
    private static func pointerInMenuBar() -> Bool {
        let pointer = NSEvent.mouseLocation
        return MenuBarGeometry.menuBarContains(x: pointer.x, y: pointer.y, displays: displayMetrics())
    }

    /// Each display as AppKit reports it, the main display first, for the menu bar's geometry.
    private static func displayMetrics() -> [DisplayMetrics] {
        NSScreen.screens.map { screen in
            DisplayMetrics(
                frame: ScreenRect(
                    x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: screen.frame.height),
                visibleFrame: ScreenRect(
                    x: screen.visibleFrame.minX, y: screen.visibleFrame.minY, width: screen.visibleFrame.width,
                    height: screen.visibleFrame.height),
                safeAreaTop: screen.safeAreaInsets.top)
        }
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
    private let zones: ZonesController
    private let layout: LayoutController
    var scanner: ScannerHealth = .notAsked

    init(
        store: DataStore, settingsFile: SettingsFile, language: LanguageModel, previousSession: PreviousSession,
        permissions: PermissionsModel, loginItem: LoginItemModel, menuBar: MenuBarModel, zones: ZonesController,
        layout: LayoutController
    ) {
        self.zones = zones
        self.layout = layout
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
                scannerAnswering: menuBar.scannerState != .notAnswering, scannerTrust: permissions.scannerTrust),
            zones: zones.diagnostics,
            layout: layout.diagnostics
        )
    }
}

#if DEBUG || NOOKBAR_MEASURE
    /// `-NookBarDrags record` (Debug and measure builds): NookBar may not post, so that a new item goes to the unplaced
    /// list and no run drags, and a drag that reaches it anyway is logged and never posted (R7, INV4).
    nonisolated final class RecordingDragger: ItemDragging {
        var canPost: Bool { false }

        func drag(from start: ScreenPoint, to end: ScreenPoint, pace: DragPace) async throws {
            NookBarLog.layout.notice("Recorded a drag without posting it")
            throw DragError.unavailable
        }

        func releaseHeld() {}
    }
#endif
