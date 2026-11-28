import AppKit
import NookBarCore
import NookBarPlatform
import NookBarStorage
import NookBarUI
import UniformTypeIdentifiers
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
    private let ownItems: OwnItemsController
    private let secondaryBar: SecondaryBarController
    private let shortcuts: ShortcutsController
    private let quickSearch: QuickSearchController
    private let pointerReveal: PointerRevealController
    private let pressShield: PressShieldController
    private let userDragSync: UserDragSync
    private let fullReading: FullReadingRequest
    private let profiles: ProfilesController
    private let rules: RulesController
    private let style: StyleController
    private let session: SessionMarker
    private let settingsFile: SettingsFile
    private let diagnostics: DiagnosticsSource
    private let welcome: WelcomeWindowController
    /// NookBar's helper beside System Settings while a permission's Allow… or Open System Settings asks for it (PERM-11).
    private let permissionHelper: PermissionHelperController
    private var reopenRequests: ReopenRequests?
    private var termination: TerminationSignal?
    private var activation: AppActivation?
    private var displayChanges: (any NSObjectProtocol)?
    private var appActivations: (any NSObjectProtocol)?
    private var spaceChanges: (any NSObjectProtocol)?
    private var wakes: (any NSObjectProtocol)?
    private var accessibilityOptions: (any NSObjectProtocol)?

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
        // Permissions are read with checks that never prompt, and asked for only on Allow…, which also opens System
        // Settings with the helper beside it; Restart NookBar applies Screen Recording (ADR-FURL-2026-11-16-001), and,
        // on the helper read as allowed, lets NookBar read a row removed while it ran (SPEC-FURL-2026-11-18-007).
        let permissionsAccess = SystemPermissions()
        let permissions = PermissionsModel(
            checker: permissionsAccess, requester: permissionsAccess, systemSettings: SystemSettingsPanes(),
            store: settingsFile,
            restarter: AppRestarter(arguments: Self.restartArguments, reason: .screenRecording),
            accessibilityRestarter: AppRestarter(arguments: Self.restartArguments, reason: .accessibility))
        permissions.onChange = { permission, state in
            NookBarLog.app.notice(
                "Permission \(permission.rawValue, privacy: .public) is \(state.rawValue, privacy: .public)")
        }
        permissions.onHelperEnd = { permission, helperEnd in
            NookBarLog.app.notice(
                "Closed the permission helper for \(permission.rawValue, privacy: .public): \(helperEnd.rawValue, privacy: .public)"
            )
        }
        let permissionHelper = PermissionHelperController(
            model: permissions, locator: SystemSettingsPanes(), displays: { Self.displayMetrics() },
            presenter: PermissionHelperPanel(bundleURL: Bundle.main.bundleURL, icon: NSApp.applicationIconImage))
        permissionHelper.onShown = { permission in
            // SPEC-FURL-2026-11-18-007 R4: the helper asked for while the row read Allowed says so.
            if permissions.helperReadsAllowed {
                NookBarLog.app.notice(
                    "Showed the permission helper for \(permission.rawValue, privacy: .public), read as allowed")
            } else {
                NookBarLog.app.notice("Showed the permission helper for \(permission.rawValue, privacy: .public)")
            }
        }
        self.permissionHelper = permissionHelper
        let loginItem = LoginItemModel(item: MainAppLoginItem())
        loginItem.onRead = { status in
            NookBarLog.app.notice("Open at login status: \(status.rawValue, privacy: .public)")
        }
        // Other apps' items are read only in NookBarScanner, on events and never on a timer (SCAN-01, SCAN-08).
        let scanner = ScannerClient()
        self.scanner = scanner
        let runningApps = RunningApps()
        self.runningApps = runningApps
        // The running system's major version: the macOS 26 fallbacks of the window list and the press shields' level
        // depend on it (ADR-FURL-2026-11-26-006, R3 and R4 of SPEC-FURL-2026-11-28-001).
        let osMajorVersion = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let windows = MenuBarWindows(osMajorVersion: osMajorVersion)
        // What keeps NookBar from dragging (HIDE-24); the zones read its Mission Control too, which covers NookBar's icon
        // while the menu bar stays on screen (T4 of SPEC-FURL-2026-11-13-002).
        let dragGuard = DragGuard(menuBar: windows)
        self.dragGuard = dragGuard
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
        // The group buttons' titles follow the apps that run (BAR-07); set once the items exist, below.
        var appsChanged: (() -> Void)?
        runningApps.onChange = { launched in
            menuBar.note(.appsChanged(launched: launched))
            appsChanged?()
        }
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
        let marginTrimmer = StatusItemMarginTrimmer()
        let zones = ZonesController(
            icon: statusItem.host,
            makeItem: { control in
                // An extension and the filler start at 0 pt and a divider at 1 pt until `start()` places them and
                // applies trimmed shown states (`SPEC-FURL-2026-11-24-005`).
                StatusBarItem(
                    control, length: control.isExtension || control.isFiller ? 0 : DividerLength.shown,
                    nameSuffix: nameSuffix, marginTrimmer: marginTrimmer,
                    isTagged: { SyntheticEvents.isTagged($0) })
            },
            store: settingsFile,
            windows: windows,
            pointerInMenuBar: { Self.pointerInMenuBar() },
            reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
            ticker: DisplayLinkTicker(),
            uncleanStart: previousSession == .endedAbnormally,
            collapseAfterLaunch: Self.collapseAfterLaunch,
            displays: { Self.displayMetrics() },
            iconDisplay: { Self.key(of: statusItem.host.anchor) },
            missionControlOpen: { dragGuard.missionControlOpen },
            mouseButtonDown: { dragGuard.mouseButtonDown },
            marginTrimmer: marginTrimmer)
        self.zones = zones
        zonesForReadings = zones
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
        // EventDragger posts both the drags and the delegated clicks (ADR-FURL-2026-11-19-002); a recording copy posts
        // neither.
        let dragger: any ItemDragging & ItemClicking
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
        layout.onEvent = { event in
            let layoutLine = event.logLine
            NookBarLog.layout.notice("\(layoutLine, privacy: .public)")
            // R3.g, R3.h of SPEC-FURL-2026-11-21-001: a mode moves items without saving them; every item counts meanwhile.
            if case .mode = event {
                zones.savedArrangementChanged()
            }
        }
        layout.onArranged = { reading in menuBar.take(arranged: reading) }
        // R3 of SPEC-FURL-2026-11-21-006: after a Space change, a reading for a notch move waiting to be tried again.
        layout.onWantsReading = { menuBar.note(.spaceChanged) }
        zones.onEveryZoneShown = { menuBar.note(.zonesShown) }

        // The secondary bar and the user's own items (slice 6): spacers, groups and widgets from layout.json, made
        // after NookBar's six; delegated clicks through EventDragger after a lease of the item's zone.
        let ownItemsFile = OwnItemsFile(store: store) { error in
            NookBarLog.bar.error("Could not save layout.json: \(NookBarLog.describe(error), privacy: .public)")
        }
        if ownItemsFile.setAside != nil {
            NookBarLog.bar.notice("layout.json could not be read and was set aside; no spacer, group or widget is made")
        }
        let ownItems = OwnItemsController(
            store: ownItemsFile,
            makeItem: { kind, id in
                OwnStatusBarItem(
                    kind, id: id, nameSuffix: nameSuffix, isTagged: { SyntheticEvents.isTagged($0) })
            },
            mover: layout,
            showEveryZone: { zones.showEveryZone() },
            hoverDelay: { [settingsFile] in settingsFile.settings.menuBar.hoverDelay })
        self.ownItems = ownItems
        layout.ownItemSpans = { [weak ownItems] in ownItems?.ownItemSpans ?? [:] }
        layout.ownItemInfo = { [weak ownItems] key in
            guard let (kind, id) = key.ownItem else { return nil }
            switch kind {
            case .spacer:
                return ("NookBar", String(localized: "Spacer"))
            case .group:
                let name = ownItems?.items.groups.first { $0.id == id }?.name
                return ("NookBar", (name?.isEmpty == false) ? name : String(localized: "Group"))
            case .widget:
                let widget = ownItems?.items.widgets.first { $0.id == id }
                let label = widget.map { $0.badge.isEmpty ? $0.action.effective.title : $0.badge }
                return ("NookBar", label)
            }
        }
        ownItems.onOwnItemRemoved = { [weak layout] key in
            layout?.removeOwnItemKey(key)
        }
        ownItems.onStructureChanged = { [weak zones, weak menuBar] _ in
            guard zones?.everyZoneShown == true else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                if zones?.everyZoneShown == true {
                    menuBar?.note(.zonesShown)
                }
            }
        }
        let menuBarOwner: () -> Int32? = { NSWorkspace.shared.menuBarOwningApplication?.processIdentifier }
        let delegator = ClickDelegator(
            zones: zones, scanner: scanner, apps: runningApps, clicker: dragger, conditions: dragGuard,
            windows: windows,
            displays: { Self.displayMetrics() },
            accessibilityGranted: { permissions.state(of: .accessibility) == .granted }, menuBarOwner: menuBarOwner,
            isArranging: { layout.isArranging }, recordsClicks: Self.recordDrags,
            repairControls: { [weak layout] in await layout?.repairControlsAndWait() ?? false },
            iconDisplay: { Self.key(of: statusItem.host.anchor) })
        // R3 of SPEC-FURL-2026-11-19-004: what each reading found for the clicked item, in numbers only.
        delegator.onReading = { note in
            let readingLine = note.logLine
            NookBarLog.bar.notice("\(readingLine, privacy: .public)")
        }
        // BAR-15 (slice 14): a press of an item that had no room, by its outcome only.
        delegator.onPress = { outcome in
            let pressLine = outcome.logLine
            NookBarLog.scanner.notice("\(pressLine, privacy: .public)")
        }
        let secondaryBar = SecondaryBarController(
            settings: settingsFile, zones: zones, delegator: delegator, scanner: scanner, apps: runningApps,
            pictures: MenuBarPictures(),
            screenRecordingGranted: { permissions.state(of: .screenRecording) == .granted },
            accessibilityGranted: { permissions.state(of: .accessibility) == .granted },
            zonesShown: { zones.everyZoneShown }, menuBarOwner: menuBarOwner,
            displays: { Self.displayMetrics() }, ownItems: { ownItems.items },
            presenter: {
                SecondaryBarPanel(
                    appIcon: { Self.appIcon($0) },
                    reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
                    isTagged: { SyntheticEvents.isTagged($0) })
            })
        self.secondaryBar = secondaryBar
        let barLog: (BarEvent) -> Void = { event in
            let barLine = event.logLine
            NookBarLog.bar.notice("\(barLine, privacy: .public)")
        }
        secondaryBar.onEvent = barLog
        ownItems.onEvent = barLog
        ownItems.onGroupClick = { id, anchor in secondaryBar.openGroup(id, anchor: Self.clickAnchor(anchor)) }
        ownItems.onGroupHover = { id, anchor in
            secondaryBar.openGroup(id, anchor: Self.clickAnchor(anchor), fromHover: true)
        }
        ownItems.onWidgetClick = { action, anchor in
            let anchor = Self.clickAnchor(anchor)
            Task { @MainActor in await secondaryBar.perform(action, anchor: anchor) }
        }
        // HIDE-06: a click on the icon that would show a zone whose items do not fit opens the secondary bar instead.
        // HIDE-09: the click counts for the display whose menu bar the pointer is on, read at the click.
        statusItem.onClick = { action in
            let anchor = Self.clickAnchor(statusItem.host.anchor)
            Task { @MainActor in await secondaryBar.iconClicked(action, anchor: anchor) }
        }
        // HIDE-05: on a main display wider than 2560 pt where Hidden fits, auto-collapse leaves it shown.
        zones.keepsHiddenOnAutoCollapse = { await secondaryBar.keepsHiddenShown() }
        // R1, R2 of SPEC-FURL-2026-11-20-003: Hidden held on the display in use while it has room, from the bar's full reading.
        zones.answersRoom = { key in await secondaryBar.roomAnswer(on: key) }
        // R3 of SPEC-FURL-2026-11-21-001: Always hidden counts another app's named item only when the saved layout keeps
        // it there.
        zones.savedArrangement = { [weak layout] in layout?.savedArrangement }

        // Slice 7: global shortcuts through Carbon's hotkeys, with no key monitor (PERM-06); Quick Search over the
        // secondary bar's delegated clicks; Hidden shown from the pointer over NookBar's collapsed items (HIDE-03).
        let shortcuts = ShortcutsController(settings: settingsFile, registrar: CarbonHotkeys())
        self.shortcuts = shortcuts
        let quickSearch = QuickSearchController(
            rows: { [settingsFile] in
                QuickSearchRows.rows(
                    reading: secondaryBar.lastFullReading, running: secondaryBar.running,
                    layoutUnsettled: settingsFile.settings.layoutUnsettled)
            },
            shortcut: { key in shortcuts.bindings.combo(for: .item(key))?.displayText },
            pictures: { secondaryBar.pictures },
            accessibilityGranted: { permissions.state(of: .accessibility) == .granted },
            isRunning: { secondaryBar.running.contains($0) },
            delegator: delegator,
            display: { BarAnchor.display(under: Self.pointer(), in: Self.displayMetrics()) },
            presenter: {
                QuickSearchPanel(
                    appIcon: { Self.appIcon($0) },
                    reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
            })
        self.quickSearch = quickSearch
        // Slice 8 (SPEC-FURL-2026-11-09-010): profiles, Focus Mode, Clean Setup and the Focus filter. Every switch is a
        // run of the layout controller, so only EventDragger posts its drags (ADR-FURL-2026-11-08-003).
        let profiles = ProfilesController(layout: layout, settings: settingsFile, files: ProfileFileAccess())
        self.profiles = profiles
        profiles.onEvent = { event in
            let profileLine = event.logLine
            NookBarLog.layout.notice("\(profileLine, privacy: .public)")
        }
        // Q9: a request from the menu or a shortcut that is refused opens Settings › Profiles, which says why.
        profiles.onNeedsAttention = { showSettings?(.profiles) }
        // SEARCH-09: a deleted profile's shortcut goes with it.
        profiles.onDeleted = { _ in
            shortcuts.pruneProfiles(keeping: Set(profiles.profiles.map(\.id)), profilesWereRead: true)
        }
        statusItem.profileMenu = { profiles.menu }
        statusItem.quickActions = {
            StatusItemController.QuickActions(
                hiddenShown: zones.visibility.isShown(.hidden),
                alwaysHiddenShown: zones.visibility.isShown(.alwaysHidden),
                isUnsettled: layout.isUnsettled,
                canRestore: layout.canDrag,
                toggleHidden: {
                    let anchor = Self.clickAnchor(statusItem.host.anchor)
                    Task { @MainActor in await secondaryBar.iconClicked(.toggleHidden, anchor: anchor) }
                },
                toggleAlwaysHidden: {
                    let anchor = Self.clickAnchor(statusItem.host.anchor)
                    Task { @MainActor in await secondaryBar.iconClicked(.toggleAlwaysHidden, anchor: anchor) }
                },
                openSecondaryBar: {
                    let anchor = Self.clickAnchor(statusItem.host.anchor)
                    Task { @MainActor in await secondaryBar.perform(.secondaryBar, anchor: anchor) }
                },
                openQuickSearch: { quickSearch.open() },
                restoreLayout: { layout.restore() })
        }
        // Slice 9 (SPEC-FURL-2026-11-09-013): rules, approvals and leases. A rule shows zones through the zones' holds,
        // never a drag; a Switch profile is a run of the layout controller; a shell command runs only with its approval,
        // as zsh -f with a fixed environment (ADR-FURL-2026-10-22-005, ADR-FURL-2026-10-22-006).
        let rulesFile = RulesFile(store: store) { error in
            NookBarLog.app.error("Could not save rules.json: \(NookBarLog.describe(error), privacy: .public)")
        }
        let ruleLogFile = RuleLogFile(store: store) { error in
            NookBarLog.app.error("Could not save rule-log.json: \(NookBarLog.describe(error), privacy: .public)")
        }
        let wifiSource = WiFiNetwork()
        let rules = RulesController(
            store: rulesFile, logStore: ruleLogFile,
            sources: RuleSourceSet(
                apps: runningApps, power: PowerSources(), wifi: wifiSource, bluetooth: BluetoothDevices(),
                clock: ClockChanges(), displays: ConnectedDisplays(), appearance: SystemAppearanceObserver()),
            runner: ShellCommandRunner(), approvals: CommandApprovals(),
            // RULE-14: Automation of an AppleScript rule's app, read without a prompt and asked only on Allow…
            // (ADR-FURL-2026-11-10-004).
            automation: SystemPermissions.Automation(),
            holder: zones, profiles: profiles, copier: Pasteboard(), systemSettings: SystemSettingsPanes())
        // RULE-08 (slice 14): icon checks read the bar through NookBarScanner, then picture the item without NookBar's
        // windows, only while Check Icon Changes is on and Screen Recording is granted.
        let capture = MenuBarCapture()
        rules.iconSource = IconCheckSource(
            isOn: { [settingsFile] in settingsFile.settings.rules.checkIconChanges },
            granted: { permissions.state(of: .screenRecording) == .granted },
            menuBarShown: { windows.mainMenuBarOnScreen },
            read: {
                guard let scan = try? await scanner.scan(runningApps.scanTargets()) else { return nil }
                return MenuBarReading(scan: scan, readAt: .now, readDate: Date())
            },
            menusEnd: {
                guard let owner = menuBarOwner() else { return nil }
                return (try? await scanner.menusEnd(of: owner)) ?? nil
            },
            displays: { Self.displayMetrics() },
            grays: { frame in await capture.grays(of: frame) })
        rules.checkIconChanges = settingsFile.settings.rules.checkIconChanges
        rules.onCheckIconChanges = { [settingsFile] on in
            var settings = settingsFile.settings
            settings.rules.checkIconChanges = on
            settingsFile.update(settings)
        }
        self.rules = rules
        rules.onEvent = { event in
            let ruleLine = event.logLine
            NookBarLog.rules.notice("\(ruleLine, privacy: .public)")
        }
        // PERM-05: Location and Bluetooth are read, and offered, only while a rule needs them.
        rules.onNeedsChange = { needs in permissions.setNeeded(needs) }
        // Slice 11: the style's overlays, one per styled display at the menu bar's level, behind the Window Server's
        // menu bar windows, made from settings.json alone; NookBar writes no setting of macOS for them (STYLE-08).
        let style = StyleController(
            store: settingsFile, windows: windows, displays: { Self.displayMetrics() },
            makeOverlay: { display, level in
                StyleOverlayPanel(
                    level: level,
                    makeTicker: {
                        DisplayLinkTicker(
                            screen: {
                                NSScreen.screens.first { DisplayKeys.key(of: $0) == display.key && display.key != nil }
                                    ?? NSScreen.screens.first { DisplayMetrics($0).frame == display.frame }
                                    ?? NSScreen.main
                            }, fullRate: true)
                    })
            },
            darkBar: { statusItem.barIsDark }, options: { Self.accessibilityOptions() }, wallpaper: WallpaperSampler())
        self.style = style
        style.onEvent = { [weak secondaryBar] event in
            let styleLine = event.logLine
            NookBarLog.style.notice("\(styleLine, privacy: .public)")
            secondaryBar?.refreshAppearance()
        }
        // Slice 14: the pills read the bar once after the zones change (STYLE-09), and Measure the Menu Bar pictures
        // the bar without NookBar's windows while Screen Recording is granted (STYLE-16).
        style.readBar = {
            guard let scan = try? await scanner.scan(runningApps.scanTargets()) else { return nil }
            return MenuBarReading(scan: scan, readAt: .now, readDate: Date())
        }
        // Any of NookBar's items drawn, the dividers too, so that the guard also holds while the user hides the icon
        // (ADR-FURL-2026-11-26-005, R2 of SPEC-FURL-2026-11-28-001).
        style.expectsOwnItemInReading = { [weak zones] in !(zones?.ownSpans.isEmpty ?? true) }
        style.measureBar = { strip in await capture.luminance(of: strip) }
        style.screenRecordingGranted = { permissions.state(of: .screenRecording) == .granted }
        let logZone = zones.onEvent
        zones.onEvent = { [weak zones] event in
            logZone?(event)
            if event.shouldSettleStyle {
                style.zonesChanged(pruning: Self.styleCollapsePrune(for: event, zones: zones))
            }
        }
        rules.appChoices = { Self.appChoices() }
        rules.currentWiFi = { wifiSource.currentSSID() }
        rules.displayChoices = { ConnectedDisplays.choices() }
        rules.chooseApp = { Self.chooseApplication() }
        rules.appName = { Self.appName($0) }
        secondaryBar.iconAnchor = { statusItem.host.anchor }
        ownItems.onItemsChanged = { [weak secondaryBar] in secondaryBar?.refreshAppearance() }
        style.onStyleChanged = { [weak secondaryBar] in secondaryBar?.refreshAppearance() }
        zones.onRuleLeasesCleared = { [weak rules] in rules?.noteUserCollapsedZones() }
        secondaryBar.onRuleOverflowDismissed = { [weak rules] in rules?.noteOverflowDismissed() }
        rules.revealOverflow = { zone in await secondaryBar.openForRuleOverflow(zone) }
        rules.endOverflow = { zone in secondaryBar.closeRuleOverflow(zone) }
        let logPermission = permissions.onChange
        permissions.onChange = { permission, state in
            logPermission?(permission, state)
            rules.permissionsChanged(granted: permissions.ruleGrants)
            if permission == .screenRecording {
                rules.iconOptionsChanged()
                style.screenRecordingChanged()
                secondaryBar.reloadSettings()
            }
        }
        // R7.b: macOS's answer to a Location or Bluetooth prompt reaches the rules without a relaunch.
        permissionsAccess.onAuthorizationChange = { permissions.refresh() }
        secondaryBar.onFocusMode = { profiles.toggleFocusMode(from: .menu) }
        // A Quick Search widget opens or closes Quick Search as its shortcut does (R2 of SPEC-FURL-2026-11-13-004).
        secondaryBar.onQuickSearch = { quickSearch.toggle(.widget) }
        FocusFilterBridge.listProfiles {
            profiles.profiles.map { ProfileEntity(id: $0.id, name: $0.name, symbol: $0.symbol) }
        }
        // R1: opening Quick Search closes the secondary bar, and opening the bar closes Quick Search.
        quickSearch.onOpen = { secondaryBar.close(.quickSearch) }
        secondaryBar.onOpen = { quickSearch.close(.secondaryBar) }
        quickSearch.onAllowAccessibility = { permissions.allow(.accessibility) }
        quickSearch.onNeedsAccessibility = { showSettings?(.permissions) }
        quickSearch.onEvent = { event in
            let searchLine = event.logLine
            NookBarLog.shortcuts.notice("\(searchLine, privacy: .public)")
        }
        // R5: under the icon when it shows on the display under the pointer, else at that display's right end.
        let shortcutAnchor = {
            BarAnchor.forShortcut(
                icon: statusItem.host.anchor, iconShown: !statusItem.isHidden, pointer: Self.pointer(),
                displays: Self.displayMetrics())
        }
        // R5, R6: what each press does; R7: a press counts until its action took effect.
        shortcuts.perform = { action in
            switch action {
            case .toggleHidden, .toggleAlwaysHidden:
                // HIDE-06's path, as a click or an Option-click on the icon: the zones' first frame, or the secondary
                // bar opening or closing instead.
                // The bar of the display the press is for, since each display has one (review F3).
                let frames = zones.lengthFrames
                let anchor = shortcutAnchor()
                let display = Self.key(of: anchor)
                let wasOpen = secondaryBar.isOpen(on: display)
                await secondaryBar.iconClicked(
                    action == .toggleHidden ? .toggleHidden : .toggleAlwaysHidden, anchor: anchor)
                await Self.wait { zones.lengthFrames != frames || secondaryBar.isOpen(on: display) != wasOpen }
            case .secondaryBar:
                await secondaryBar.perform(.secondaryBar, anchor: shortcutAnchor())
            case .quickSearch:
                quickSearch.toggle()
            case .navigate:
                quickSearch.toggleNavigation()
            case .hideIcon:
                shortcuts.toggleIconHidden()
            case .focusMode:
                profiles.toggleFocusMode(from: .shortcut)
            case .profile(let id):
                profiles.request(id, source: .shortcut)
            case .item(let key):
                // R6: Quick Search's press, which counts once its lease began (Q10) or it ended without one.
                let ended = Flag()
                Task { @MainActor in
                    await quickSearch.pressItem(key)
                    ended.isSet = true
                }
                await Self.wait { zones.isLeased || ended.isSet }
            }
        }
        shortcuts.onEvent = { event in
            if case .pressed(let actionName, let milliseconds) = event {
                NookBarLog.signposter.emitEvent("Shortcut", "\(actionName, privacy: .public) \(milliseconds) ms")
            }
            let shortcutLine = event.logLine
            NookBarLog.shortcuts.notice("\(shortcutLine, privacy: .public)")
        }
        // HIDE-11: the icon hides by its length, never by `isVisible` (ADR-FURL-2026-11-25-002).
        shortcuts.onIconHiddenChange = { hidden in statusItem.setHidden(hidden) }
        final class MenusEndCache {
            var pid: pid_t?
            var value: Double?
        }
        let menusEndCache = MenusEndCache()
        let refreshMenusEnd: @MainActor (Bool) -> Void = { force in
            guard let pid = menuBarOwner() else { return }
            guard force || menusEndCache.pid != pid else { return }
            menusEndCache.pid = pid
            menusEndCache.value = nil
            Task { @MainActor in
                do {
                    let end = try await scanner.menusEnd(of: pid)
                    if menusEndCache.pid == pid {
                        menusEndCache.value = end
                        style.menusEndChanged(end)
                    }
                } catch {
                    if menusEndCache.pid == pid {
                        menusEndCache.pid = nil
                        menusEndCache.value = nil
                        // The split bar must not keep the previous app's menu width (review F9).
                        style.menusEndChanged(nil)
                    }
                }
            }
        }
        style.onSplitBarEnabled = { refreshMenusEnd(true) }
        let pointerReveal = PointerRevealController(
            settings: settingsFile, frames: { zones.ownFrames }, visibility: { zones.visibility },
            displays: { Self.displayMetrics() },
            menusEnd: {
                guard let pid = menuBarOwner(), menusEndCache.pid == pid else { return nil }
                return menusEndCache.value
            },
            alwaysHiddenEmpty: { zones.alwaysHiddenIsEmpty }, alwaysHiddenHoldsItems: { zones.alwaysHiddenHoldsItems },
            monitor: MenuBarPointerMonitor(
                isTagged: { SyntheticEvents.isTagged($0) }, displays: { Self.displayMetrics() }))
        self.pointerReveal = pointerReveal
        pointerReveal.onBarEntered = {
            refreshMenusEnd(false)
            secondaryBar.notePointerInMenuBar(true)
        }
        pointerReveal.onBarExited = {
            secondaryBar.notePointerInMenuBar(false)
        }
        pointerReveal.isBlocked = { secondaryBar.isOpen || quickSearch.isOpen }
        // R4 of SPEC-FURL-2026-11-19-002: an arrow's collapse leaves the pointer where Hidden now reveals.
        zones.onArrowCollapse = { [weak pointerReveal] in pointerReveal?.spendGesture() }
        // HIDE-09: an arrow's press counts for the display whose menu bar it was on (review W5).
        zones.pressDisplay = { BarAnchor.display(under: Self.pointer(), in: Self.displayMetrics())?.key }
        pointerReveal.onShowGesture = { gesture in
            let anchor = shortcutAnchor()
            let fromHover = gesture == .hover
            Task { @MainActor in
                await secondaryBar.iconClicked(.toggleHidden, anchor: anchor, fromHover: fromHover)
            }
        }
        // HIDE-09: the gesture counts for the display under the pointer.
        pointerReveal.onHide = {
            zones.click(.toggleHidden, from: BarAnchor.display(under: Self.pointer(), in: Self.displayMetrics())?.key)
        }
        pointerReveal.profileLocked = profiles.active?.locked == true
        // HIDE-35, ADR-FURL-2026-11-26-006: a transparent panel of NookBar's, one level above the menu/status bar, over each
        // long drawn item of a collapsed pair, so that a press on the empty stretch reaches NookBar and macOS draws no
        // pressed capsule across it. The pointer's gestures still come through pointerReveal's monitors.
        let pressShield = PressShieldController(
            facts: { zones.pressShieldFacts }, displays: { Self.displayMetrics() },
            makeShield: {
                PressShieldPanel(
                    level: PressShield.windowLevel(
                        menuLevel: windows.menuLevel,
                        statusLevel: Int(CGWindowLevelForKey(.statusWindow)),
                        osMajorVersion: osMajorVersion))
            })
        self.pressShield = pressShield
        // R3.b: one line when the shielded items change; a shield that only follows its item's window is not logged
        // again, as a ⌘-drag in the bar moves that window many times.
        var shieldedItems: Set<ControlItem> = []
        pressShield.onChange = { rects in
            let items = Set(rects.keys)
            guard items != shieldedItems else { return }
            shieldedItems = items
            let shieldLine = PressShield.logLine(rects)
            NookBarLog.zones.notice("\(shieldLine, privacy: .public)")
        }
        zones.onPressShieldFactsChange = { [weak pressShield] in pressShield?.update() }
        var lastActiveProfileID = profiles.active?.id
        layout.onProfilesChanged = { [weak pointerReveal, weak style] next in
            pointerReveal?.profileLocked = next?.active?.locked == true
            // R3.h of SPEC-FURL-2026-11-21-001: Always hidden counts against the saved layout, so it counts again.
            zones.savedArrangementChanged()
            let activeID = next?.active?.id
            if activeID != lastActiveProfileID {
                lastActiveProfileID = activeID
                if let appearance = next?.active?.appearance {
                    style?.applyProfileAppearance(appearance)
                }
            }
        }
        let userDragSync = UserDragSync(
            everyZoneShown: { zones.everyZoneShown },
            accessibilityGranted: { permissions.state(of: .accessibility) == .granted },
            beginLease: { zones.beginLease(.alwaysHidden) },
            endLease: { zones.endLease($0) },
            scanWithFollowUp: { menuBar.note(.userDrag) },
            scanSettledAndWait: { await menuBar.scanUserDragAndWait() })
        self.userDragSync = userDragSync
        pointerReveal.onUserDragInMenuBar = { [weak userDragSync] in
            userDragSync?.handleDrag()
        }

        dragGuard.onSpaceChange = {
            layout.spaceChanged()
            secondaryBar.close(.spaceChanged)
            quickSearch.close(.spaceChanged)
        }

        menuBar.onScan = { trigger, reading, onScreen, decision in
            let scanLine = reading.logLine(trigger: trigger, mainMenuBarOnScreen: onScreen, decision: decision)
            NookBarLog.scanner.notice("\(scanLine, privacy: .public)")
            zones.noteReading(reading, mainMenuBarOnScreen: onScreen)
            // A run's last reading went through the layout already.
            if trigger != .arranged {
                layout.noteReading(
                    reading, mainMenuBarOnScreen: onScreen, decision: decision, afterUserDrag: trigger == .userDrag)
            }
            secondaryBar.noteReading(reading, mainMenuBarOnScreen: onScreen)
            rules.noteReading(reading, mainMenuBarOnScreen: onScreen)
            style.itemsRead(reading, trusted: reading.scan.trusted)
            ownItems.refreshTitles(reading: secondaryBar.lastFullReading, running: secondaryBar.running)
        }
        // The zones collapse back as saved only once the launch's scan has read the bar with every zone shown, or failed
        // (R8), whatever trigger carried it, after letting any launch picture capture finish first (SPEC-005 R6).
        let focusFilterConnected = Flag()
        let launchGate = LaunchGate()
        menuBar.onLaunchScanEnded = {
            Task { @MainActor in
                await secondaryBar.finishPendingCapture()
                zones.noteLaunchScanEnded()
                // PROF-03: the Focus filter acts once launching has ended, and a Focus already on is read once.
                if !focusFilterConnected.isSet {
                    focusFilterConnected.isSet = true
                    FocusFilterBridge.connect { profiles.focusFilter($0) }
                    Task { @MainActor in
                        let current = await FocusFilterBridge.current()
                        let state = current == nil ? "unavailable" : current == .some(nil) ? "no profile" : "a profile"
                        let profileLine = ProfileEvent.focusFilter("at launch, \(state)").logLine
                        NookBarLog.layout.notice("\(profileLine, privacy: .public)")
                        if let current {
                            profiles.focusFilter(current)
                        }
                    }
                }
                #if DEBUG
                    HotkeyBench.startOnce(shortcuts: shortcuts, quickSearch: quickSearch)
                #endif
                #if DEBUG || NOOKBAR_MEASURE
                    StyleBench.startOnce(style: style)
                #endif
                launchGate.finish()
            }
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
            permissions: permissions, loginItem: loginItem, menuBar: menuBar, zones: zones, layout: layout,
            secondaryBar: secondaryBar, shortcuts: shortcuts, profiles: profiles, rules: rules, style: style)
        self.diagnostics = diagnostics
        appsChanged = { ownItems.refreshTitles(reading: secondaryBar.lastFullReading, running: secondaryBar.running) }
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
        // BAR-08, BAR-09 (slice 13): the global spacing keys, written only by Apply Spacing and Restore Apple's Spacing.
        let spacing = SpacingModel(store: SystemSpacingDefaults())
        spacing.onEvent = { event in
            let spacingLine = event.logLine
            NookBarLog.app.notice("\(spacingLine, privacy: .public)")
        }
        let settingsModel = SettingsModel(
            store: settingsFile, language: language, about: about, permissions: permissions, loginItem: loginItem,
            menuBar: menuBar, zones: zones, layout: layout, secondaryBar: secondaryBar, ownItems: ownItems,
            shortcuts: shortcuts, pointerReveal: pointerReveal, profiles: profiles, rules: rules, style: style,
            spacing: spacing, appIcon: { Self.appIcon($0) })
        settingsModel.backup = BackupModel(
            files: ProfileFileAccess(), settingsStore: settingsFile, ownItems: ownItems, layout: layout, rules: rules,
            reloadSettings: { [weak settingsModel] in settingsModel?.reloadAllSettings() },
            onPruneShortcuts: { kept in shortcuts.pruneProfiles(keeping: kept, profilesWereRead: true) })
        // R2 of SPEC-FURL-2026-11-19-001: Menu Bar shown with no full reading reads the bar with every zone shown, under a
        // lease that ends once the reading is in, so that its zones show as wells without Read Again.
        let fullReading = FullReadingRequest(
            hasFullReading: { layout.lastFullReading != nil },
            canRead: { permissions.state(of: .accessibility) == .granted && menuBar.scannerState != .notAnswering },
            everyZoneShown: { zones.everyZoneShown },
            beginLease: { zones.beginLease(.alwaysHidden) },
            endLease: { zones.endLease($0) },
            readAndWait: { await menuBar.noteAndWait(.zonesShown) })
        self.fullReading = fullReading
        settingsModel.onMenuBarShown = { [weak fullReading] in fullReading?.request() }
        let settings = SettingsWindowController(model: settingsModel)
        self.settings = settings
        showSettings = { section in settings.show(section: section) }
        rules.onOpenPermissions = { settings.show(section: .permissions) }
        // AUTO-01 to AUTO-06 (slice 12): AppleScript, Shortcuts, links and Settings › Rules' Run (R10 of slice 9) go
        // through one router, which reaches only these paths, those the icon, the shortcuts and the profiles take; it
        // holds what comes before the launch's scan ends.
        let commandHandlers = CommandHandlers(
            toggle: { zone in
                await secondaryBar.iconClicked(
                    zone == .alwaysHidden ? .toggleAlwaysHidden : .toggleHidden, anchor: shortcutAnchor())
            },
            show: { zone, seconds in rules.show(zone, seconds: seconds) },
            hide: { zones.hideItems() },
            openSecondaryBar: { await secondaryBar.perform(.secondaryBar, anchor: shortcutAnchor()) },
            openQuickSearch: { quickSearch.open() },
            openSettings: { section in settings.show(section: section) },
            toggleFocusMode: { source in profiles.toggleFocusMode(from: source) },
            profiles: { profiles.profiles.map { (id: $0.id, name: $0.name) } },
            requestProfile: { id, source in profiles.request(id, source: source) },
            items: { quickSearch.commandItems() },
            click: { key, button in await quickSearch.clickForCommand(key, button: button) ?? .refused(.noRoom) })
        CommandBridge.router.onEvent = { event in
            let commandLine = event.logLine
            NookBarLog.app.notice("\(commandLine, privacy: .public)")
        }
        CommandBridge.itemList = { quickSearch.commandItems() }
        CommandBridge.itemsAreNamed = { QuickSearchRows.allNamed(in: secondaryBar.lastFullReading) }
        rules.onRunCommand = { command in
            Task { @MainActor in
                _ = await CommandBridge.router.perform(command, source: .settings)
            }
        }
        // The router runs what it held once the launch's scan has ended, after the Focus filter's own start.
        launchGate.whenDone {
            CommandBridge.router.connect(commandHandlers)
        }
        secondaryBar.onOpenSettings = { section in settings.show(section: section) }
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
        // NookBarScanner again while it said it is not trusted and NookBar's own check says granted (R9). RULE-14: an
        // AppleScript rule whose app was allowed meanwhile checks at once (Q8 of SPEC-FURL-2026-11-10-006).
        activation = AppActivation {
            permissions.refreshAfterActivation()
            loginItem.refresh()
            Task { await rules.refreshAutomation() }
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
                style.rebuild(.displays)
                if style.settings.layoutMode == .splitBar {
                    refreshMenusEnd(true)
                }
                zones.displaysChanged()
                pressShield.update()
                secondaryBar.close(.displaysChanged)
                quickSearch.close(.displaysChanged)
            }
        }
        // BAR-14: another app coming to the front closes the secondary bar.
        appActivations = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                secondaryBar.close(.appActivated)
                style.rebuild(.appActivated)
                if style.settings.layoutMode == .splitBar {
                    refreshMenusEnd(true)
                } else {
                    menusEndCache.pid = nil
                    menusEndCache.value = nil
                }
            }
        }
        // R9 of slice 11: a change of Space, a wake and the accessibility display options bring the style's overlays in
        // line; a full-screen app's Space never shows them, and its menu bar's window goes a moment after the change.
        spaceChanges = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                style.spaceChanged()
                // R2.g, R2.h of SPEC-FURL-2026-11-24-002: a Space whose menu bar is away gets no press shield.
                pressShield.update()
                if style.settings.layoutMode == .splitBar {
                    refreshMenusEnd(true)
                }
            }
        }
        wakes = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                style.rebuild(.wake)
                pressShield.update()
            }
        }
        accessibilityOptions = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { style.accessibilityOptionsChanged() }
        }
        // NookBar's items are placed one after another, then the version handshake, then the first scan, which so reads
        // the bar with every zone shown; all of it off the launch path (PERF-04). The zones wait through `pause`, so that
        // they come back to the main actor after each wait (2026-11-08: an injected sleep returned off it and AppKit
        // crashed).
        Task { @MainActor in
            // Slice 11: the style's overlays come first, off the launch path, after the status item (PERF-04).
            style.start()
            await zones.start()
            // The user's own items come after NookBar's six, so that the zones' items keep their order (R5).
            await ownItems.start()
            // SEARCH-10: the shortcuts register at launch; the pointer's monitors start only for a gesture that is on.
            // A profile's shortcut whose profile is gone goes first, unless profiles.json could not be read (R8.e).
            shortcuts.pruneProfiles(
                keeping: Set(profiles.profiles.map(\.id)), profilesWereRead: profilesFile.wasRead)
            shortcuts.start()
            pointerReveal.start()
            NookBarLog.zones.notice("A menu is open at launch: \(windows.isMenuOpen)")
            // R7 of slice 10: the displays in numbers, never their UUIDs or names.
            let displays = Self.displayMetrics()
            let notched = displays.count { MenuBarGeometry.menuBar(on: $0).notch != nil }
            NookBarLog.zones.notice(
                "Displays: \(displays.count), \(notched) with a notch, \(zones.displayRecords.count) remembered")
            await logScannerVersion()
            menuBar.note(.launch)
            if style.settings.layoutMode == .splitBar {
                refreshMenusEnd(true)
            }
            // Slice 9: the rules start once NookBar's items are placed, so that a hold shows its zone at once.
            await rules.start(granted: permissions.ruleGrants)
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
    /// and NookBar's six items leave the menu bar, so no item stays out of view because of NookBar.
    func stop() {
        // R5.e, R6.e of slice 9: no source, timer or check is left, every check's process group is killed and every
        // hold ends, before the zones go.
        rules.stop()
        // R7.c of slice 11: the style's overlays close with the rest, within the 2 s of a signal.
        style.stop()
        // HIDE-34: no run goes on, and a drag under way is released, before NookBar's items go; a delegated click under
        // way ends its lease and the secondary bar closes.
        layout.stop()
        secondaryBar.stop()
        // Slice 7: every shortcut is unregistered with its latency summary logged (R7), Quick Search closes and the
        // pointer's monitors go.
        shortcuts.stop()
        quickSearch.close(.quit)
        pointerReveal.stop()
        // R3.c of SPEC-FURL-2026-11-24-002: the press shields close before NookBar's items go.
        pressShield.stop()
        userDragSync.stop()
        fullReading.stop()
        menuBar.stop()
        zones.saveState()
        settingsFile.flush()
        session.end()
        let own = ownItems.items.spacers.count + ownItems.items.groups.count + ownItems.items.widgets.count
        ownItems.removeAll()
        zones.removeAll()
        statusItem.remove()
        let controls = ControlItem.allCases.count
        NookBarLog.app.notice("Removed NookBar's \(controls) status items and \(own) own items; quitting")
    }

    /// Region of NookBar's own display whose hidden items just collapsed out of view (`Spec V2` R1).
    private static func styleCollapsePrune(
        for event: ZoneEvent, zones: ZonesController?
    ) -> StyleController.CollapsedRegion? {
        guard case .changed(let visibility, _, _, _, _, _) = event,
            !visibility.isShown(.hidden) || !visibility.isShown(.alwaysHidden),
            let frames = zones?.ownFrames,
            let iconFrame = frames[.icon]?.frame, iconFrame.minX > 0
        else { return nil }
        let displays = displayMetrics()
        guard
            let iconDisplay = displays.first(where: {
                $0.frame.minX <= iconFrame.midX && iconFrame.midX <= $0.frame.maxX
            })
        else { return nil }
        let xRange = iconDisplay.frame.minX...iconDisplay.frame.maxX
        if !visibility.isShown(.hidden) {
            return StyleController.CollapsedRegion(xRange: xRange, beforeX: iconFrame.minX)
        }
        let hiddenFloor = [frames[.alwaysHiddenDivider], frames[.alwaysHiddenExtension]]
            .compactMap { control -> Double? in
                guard let control, control.drawn, xRange.contains(control.frame.midX) else { return nil }
                return control.frame.maxX
            }
            .max()
        return StyleController.CollapsedRegion(xRange: xRange, beforeX: hiddenFloor ?? iconFrame.minX)
    }

    /// The running apps (.app bundles, both foreground and menu bar accessories), deduplicated by bundle ID.
    private static func appChoices() -> [(name: String, bundle: String)] {
        let sorted = NSWorkspace.shared.runningApplications
            .filter { app in
                app.activationPolicy != .prohibited
                    && !app.isTerminated
                    && app.bundleURL?.pathExtension == "app"
                    && app.bundleIdentifier != Self.bundleIdentifier
            }
            .sorted { lhs, rhs in
                if lhs.activationPolicy != rhs.activationPolicy {
                    return lhs.activationPolicy == .regular
                }
                let lhsName = lhs.localizedName ?? lhs.bundleIdentifier ?? ""
                let rhsName = rhs.localizedName ?? rhs.bundleIdentifier ?? ""
                return lhsName.localizedStandardCompare(rhsName) == .orderedAscending
            }
        var seen: Set<String> = []
        var result: [(name: String, bundle: String)] = []
        for app in sorted {
            guard let bundle = app.bundleIdentifier, seen.insert(bundle).inserted else { continue }
            result.append((name: app.localizedName ?? bundle, bundle: bundle))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Reduce Transparency, Increase Contrast and Reduce Motion, as the style reads them (R6, R10 of slice 11).
    private static func accessibilityOptions() -> AccessibilityOptions {
        let workspace = NSWorkspace.shared
        return AccessibilityOptions(
            reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency,
            increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
            reduceMotion: workspace.accessibilityDisplayShouldReduceMotion)
    }

    /// Whether the pointer is on the menu bar of the display it is on (HIDE-04).
    private static func pointerInMenuBar() -> Bool {
        let pointer = NSEvent.mouseLocation
        return MenuBarGeometry.menuBarContains(x: pointer.x, y: pointer.y, displays: displayMetrics())
    }

    /// Each display as AppKit reports it, the main display first, for the menu bar's geometry, its notch included, with
    /// its UUID (HIDE-09).
    static func displayMetrics() -> [DisplayMetrics] {
        NSScreen.screens.map { screen in
            var display = DisplayMetrics(screen)
            display.key = DisplayKeys.key(of: screen)
            return display
        }
    }

    /// The UUID of the display `anchor` is on, from the displays' frames (HIDE-09).
    private static func key(of anchor: BarAnchor?) -> DisplayKey? {
        guard let anchor else { return nil }
        return displayMetrics().first { $0.frame == anchor.display.frame }?.key
    }

    /// Where a click on one of NookBar's status items opens the secondary bar, and so the display it came from: the one
    /// whose menu bar the pointer is on now (R4 of slice 10).
    private static func clickAnchor(_ item: BarAnchor?) -> BarAnchor? {
        BarAnchor.forClick(item: item, pointer: pointer(), displays: displayMetrics())
    }

    /// The pointer, in AppKit's coordinates.
    private static func pointer() -> ScreenPoint {
        let location = NSEvent.mouseLocation
        return ScreenPoint(x: location.x, y: location.y)
    }

    /// R7: waits until `done` holds, checking each millisecond for at most 200 ms, so that a press counts until its
    /// action took effect.
    private static func wait(until done: () -> Bool) async {
        let deadline = ContinuousClock.now + .milliseconds(200)
        while !done(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// The icon of the app with `bundleIdentifier`, for a member of the secondary bar without a picture (BAR-02).
    private static func appIcon(_ bundleIdentifier: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier).map {
            NSWorkspace.shared.icon(forFile: $0.path)
        }
    }

    private static func appName(_ bundleIdentifier: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier),
            let bundle = Bundle(url: url)
        else { return nil }
        return (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
    }

    private static func chooseApplication() -> (name: String, bundle: String)? {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.level = .modalPanel
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
            let identifier = bundle.bundleIdentifier, !identifier.isEmpty
        else { return nil }
        let name =
            (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return (name: name, bundle: identifier)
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

/// Set once a task ended, for a wait that also ends then (R7 of slice 7).
private final class Flag {
    var isSet = false
}

/// Runs a launch-completion callback once `finish()` has completed on the main actor (SPEC-005 R6).
@MainActor
private final class LaunchGate {
    private var finished = false
    private var pending: (@MainActor () -> Void)?

    func finish() {
        finished = true
        pending?()
        pending = nil
    }

    func whenDone(_ action: @escaping @MainActor () -> Void) {
        if finished {
            action()
        } else {
            pending = action
        }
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
    private let secondaryBar: SecondaryBarController
    private let shortcuts: ShortcutsController
    private let profiles: ProfilesController
    private let rules: RulesController
    private let style: StyleController
    var scanner: ScannerHealth = .notAsked

    init(
        store: DataStore, settingsFile: SettingsFile, language: LanguageModel, previousSession: PreviousSession,
        permissions: PermissionsModel, loginItem: LoginItemModel, menuBar: MenuBarModel, zones: ZonesController,
        layout: LayoutController, secondaryBar: SecondaryBarController, shortcuts: ShortcutsController,
        profiles: ProfilesController, rules: RulesController, style: StyleController
    ) {
        self.zones = zones
        self.rules = rules
        self.style = style
        self.shortcuts = shortcuts
        self.profiles = profiles
        self.layout = layout
        self.secondaryBar = secondaryBar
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
        let displays = NookBarRuntime.displayMetrics()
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
            notch: MenuBarGeometry.hasNotch(displays),
            settings: settingsFile.settings,
            previousSession: previousSession,
            setAsideFiles: store.setAsideCopies().count,
            permissions: permissions.states,
            loginItem: loginItem.status,
            menuBar: MenuBarDiagnostics(
                reading: menuBar.reading, decision: menuBar.decision,
                scannerAnswering: menuBar.scannerState != .notAnswering, scannerTrust: permissions.scannerTrust),
            zones: zones.diagnostics,
            layout: layout.diagnostics,
            secondaryBar: secondaryBar.diagnostics,
            shortcuts: shortcuts.diagnostics,
            profiles: profiles.diagnostics,
            rules: rules.diagnostics,
            style: style.diagnostics,
            systemSpacing: SystemSpacingDefaults().current()
        )
    }
}

#if DEBUG || NOOKBAR_MEASURE
    /// `-NookBarDrags record` (Debug and measure builds): NookBar may not post, so that a new item goes to the unplaced
    /// list and no run drags, and a drag that reaches it anyway is logged and never posted (R7, INV4).
    nonisolated final class RecordingDragger: ItemDragging, ItemClicking {
        var canPost: Bool { false }

        func drag(from start: ScreenPoint, to end: ScreenPoint, pace: DragPace) async throws {
            NookBarLog.layout.notice("Recorded a drag without posting it")
            throw DragError.unavailable
        }

        func click(at point: ScreenPoint, button: ClickButton) async throws {
            NookBarLog.bar.notice("Recorded a click without posting it")
            throw DragError.unavailable
        }

        func releaseHeld() {}
    }
#endif
