/// Whether NookBarScanner answered the version handshake at launch, and how fast.
public enum ScannerHealth: Equatable, Sendable {
    case notAsked
    case answered(milliseconds: Int)
    case notAnswering
}

/// What Copy Diagnostics says of the menu bar (DIAG-01, PERF-06, SCAN-06): the last reading in counts, HIDE-19's
/// decision on it, and NookBarScanner's state.
public struct MenuBarDiagnostics: Equatable, Sendable {
    /// The last reading, nil before the first reply.
    public var reading: MenuBarReading?
    /// HIDE-19's decision on `reading`, which Copy Diagnostics leaves out while NookBarScanner does not answer.
    public var decision: LayoutSaveGate.Decision?
    /// False after a scan got no reply, until the next one does.
    public var scannerAnswering: Bool
    public var scannerTrust: ScannerTrust

    public init(
        reading: MenuBarReading? = nil, decision: LayoutSaveGate.Decision? = nil, scannerAnswering: Bool = true,
        scannerTrust: ScannerTrust = .noAnswerYet
    ) {
        self.reading = reading
        self.decision = decision
        self.scannerAnswering = scannerAnswering
        self.scannerTrust = scannerTrust
    }
}

/// What Copy Diagnostics reports (DIAG-01): versions, counts, booleans and enum cases, never a name, title, path or
/// another app's bundle ID. Each slice adds its facts: slice 2 the permission states, Open at login and the welcome;
/// slice 3 the menu bar's last reading; later ones such as item counts per zone.
/// The zones as Copy Diagnostics gives them (R12): which show, the collapsed pair (R5 of SPEC-FURL-2026-11-20-001) and
/// the width of the display NookBar's windows are on.
public struct ZoneDiagnostics: Equatable, Sendable {
    public var visibility: ZoneVisibility
    public var collapsed: CollapsedPair
    public var mainDisplayWidth: Double
    /// How many displays NookBar keeps a record of (HIDE-09, R7 of slice 10), its records in memory included.
    public var rememberedDisplays: Int

    public init(
        visibility: ZoneVisibility, collapsed: CollapsedPair, mainDisplayWidth: Double, rememberedDisplays: Int = 0
    ) {
        self.visibility = visibility
        self.collapsed = collapsed
        self.mainDisplayWidth = mainDisplayWidth
        self.rememberedDisplays = rememberedDisplays
    }
}

/// How many keys the saved layout holds in each zone, and how many new items wait to be placed (HIDE-07, HIDE-19).
public struct LayoutCounts: Equatable, Sendable {
    public var visible: Int
    public var hidden: Int
    public var alwaysHidden: Int
    public var unplaced: Int

    public init(visible: Int, hidden: Int, alwaysHidden: Int, unplaced: Int) {
        self.visible = visible
        self.hidden = hidden
        self.alwaysHidden = alwaysHidden
        self.unplaced = unplaced
    }

    /// The counts of `profile`, the saved layout.
    public init(_ profile: Profile) {
        self.init(
            visible: profile.arrangement.visible.count, hidden: profile.arrangement.hidden.count,
            alwaysHidden: profile.arrangement.alwaysHidden.count, unplaced: profile.unplaced.count)
    }

    /// The counts in words, for the log and Copy Diagnostics.
    public var description: String {
        "\(visible) visible, \(hidden) hidden, \(alwaysHidden) always hidden, \(unplaced) unplaced"
    }
}

/// What Copy Diagnostics says of the saved layout and of NookBar's arranging (R9): counts and case names only.
public struct LayoutDiagnostics: Equatable, Sendable {
    /// The saved layout's counts; nil while nothing is saved.
    public var saved: LayoutCounts?
    /// The last run's kind and result in case names, nil before the first.
    public var lastArrangement: String?
    public var dragsThisSession: Int

    public init(saved: LayoutCounts? = nil, lastArrangement: String? = nil, dragsThisSession: Int = 0) {
        self.saved = saved
        self.lastArrangement = lastArrangement
        self.dragsThisSession = dragsThisSession
    }
}

public struct DiagnosticsFacts: Equatable, Sendable {
    public var appVersion: String
    public var appBuild: String
    /// Such as `27.2 (26B123)`.
    public var macOSVersion: String
    /// Such as `arm64`.
    public var architecture: String
    /// The language the interface uses, such as `vi`.
    public var interfaceLanguage: String
    /// The choice in Settings › General › Language: `system` or a language code.
    public var languageChoice: String
    public var scanner: ScannerHealth
    public var displays: Int
    public var notch: Bool
    public var settings: NookBarSettings
    public var previousSession: PreviousSession
    public var setAsideFiles: Int
    public var permissions: [Permission: PermissionState]
    public var loginItem: LoginItemStatus
    public var menuBar: MenuBarDiagnostics
    /// Nil before the zones exist, as in tests of other lines.
    public var zones: ZoneDiagnostics?
    /// Nil before the saved layout is set up, as in tests of other lines.
    public var layout: LayoutDiagnostics?
    /// Nil before the secondary bar is set up, as in tests of other lines.
    public var secondaryBar: SecondaryBarDiagnostics?
    /// Nil before the shortcuts are set up, as in tests of other lines (slice 7, R9.c).
    public var shortcuts: ShortcutDiagnostics?
    /// Nil before the profiles are set up, as in tests of other lines (slice 8, R9.b).
    public var profiles: ProfileDiagnostics?
    /// Nil before the rules are set up, as in tests of other lines (slice 9, R8.f).
    public var rules: RuleDiagnostics?
    /// Nil before the style is set up, as in tests of other lines (slice 11, R7.f).
    public var style: StyleDiagnostics?
    /// Nil when not read, as in tests of other lines (slice 13, R4).
    public var systemSpacing: SpacingReading?

    public init(
        appVersion: String, appBuild: String, macOSVersion: String, architecture: String, interfaceLanguage: String,
        languageChoice: String, scanner: ScannerHealth, displays: Int, notch: Bool, settings: NookBarSettings,
        previousSession: PreviousSession, setAsideFiles: Int, permissions: [Permission: PermissionState],
        loginItem: LoginItemStatus, menuBar: MenuBarDiagnostics = MenuBarDiagnostics(), zones: ZoneDiagnostics? = nil,
        layout: LayoutDiagnostics? = nil, secondaryBar: SecondaryBarDiagnostics? = nil,
        shortcuts: ShortcutDiagnostics? = nil, profiles: ProfileDiagnostics? = nil, rules: RuleDiagnostics? = nil,
        style: StyleDiagnostics? = nil, systemSpacing: SpacingReading? = nil
    ) {
        self.style = style
        self.systemSpacing = systemSpacing
        self.zones = zones
        self.rules = rules
        self.profiles = profiles
        self.layout = layout
        self.secondaryBar = secondaryBar
        self.shortcuts = shortcuts
        self.permissions = permissions
        self.loginItem = loginItem
        self.menuBar = menuBar
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.macOSVersion = macOSVersion
        self.architecture = architecture
        self.interfaceLanguage = interfaceLanguage
        self.languageChoice = languageChoice
        self.scanner = scanner
        self.displays = displays
        self.notch = notch
        self.settings = settings
        self.previousSession = previousSession
        self.setAsideFiles = setAsideFiles
    }
}

/// The plain text Copy Diagnostics puts on the pasteboard (DIAG-01). It stays in English, like the log, so that whoever
/// helps can read it whatever language the interface uses.
public enum DiagnosticsReport {
    public static func text(_ facts: DiagnosticsFacts) -> String {
        let scanner =
            switch facts.scanner {
            case .notAsked: "not asked yet"
            case .answered(let milliseconds): "answered in \(milliseconds) ms"
            case .notAnswering: "not answering"
            }
        let lastStart =
            switch facts.previousSession {
            case .clean: "clean"
            case .endedAbnormally: "after an abnormal end"
            case .ownedByAnotherCopy: "next to another copy"
            }
        let loginItem =
            switch facts.loginItem {
            case .enabled: "enabled"
            case .notRegistered: "not registered"
            case .requiresApproval: "needs approval"
            case .notFound: "not found"
            }
        let welcome = facts.settings.welcome
        let menuBar = facts.menuBar
        let trust =
            switch menuBar.scannerTrust {
            case .trusted: "trusted"
            case .notTrusted: "not trusted"
            case .noAnswerYet: "no answer yet"
            }
        var reading = menuBar.reading.map { "Menu bar: \($0.summary)" } ?? "Menu bar: not read yet"
        if menuBar.reading != nil, !menuBar.scannerAnswering {
            reading += "; stale: NookBarScanner is not answering"
        }
        // Nothing is decided from a reading NookBarScanner can no longer confirm (R5 of slice 3).
        let layout =
            menuBar.scannerAnswering
            ? menuBar.decision?.logDescription ?? "not decided yet"
            : "not decided while NookBarScanner is not answering"
        func state(_ zone: Zone, in visibility: ZoneVisibility) -> String {
            visibility.isShown(zone) ? "shown" : "collapsed"
        }
        let zones =
            facts.zones.map { zones in
                "Zones: hidden \(state(.hidden, in: zones.visibility)), always hidden "
                    + "\(state(.alwaysHidden, in: zones.visibility)); "
                    + zones.collapsed.logText(windowsWidth: zones.mainDisplayWidth)
            } ?? "Zones: not set up yet"
        let hiding = facts.settings.menuBar
        let saved =
            facts.layout.map { layout in layout.saved.map(\.description) ?? "none" } ?? "not set up yet"
        return [
            "NookBar \(facts.appVersion) (\(facts.appBuild))",
            "macOS \(facts.macOSVersion), \(facts.architecture)",
            "Interface language: \(facts.interfaceLanguage) (choice: \(facts.languageChoice))",
            "NookBarScanner: \(scanner)",
            "NookBarScanner Accessibility: \(trust)",
            reading,
            "Layout: \(layout)",
            zones,
            "Hiding: icon \(hiding.iconStyle.rawValue), divider lines \(hiding.dividerLines ? "on" : "off"), "
                + "divider gap \(hiding.dividerGap.rawValue), "
                + "collapse automatically \(hiding.autoCollapse ? "on" : "off") after \(hiding.autoCollapseDelay) s",
            "Layout unsettled: \(facts.settings.layoutUnsettled ? "yes" : "no")",
            "Saved layout: \(saved)",
            "New items go to: \(hiding.newItemZone.rawValue)",
            "Last arrangement: \(facts.layout?.lastArrangement ?? "none")",
            "Drags this session: \(facts.layout?.dragsThisSession ?? 0)",
            facts.profiles?.line ?? "Profiles: not set up yet",
            facts.secondaryBar?.line ?? "Secondary bar: not set up yet",
            facts.shortcuts?.line ?? "Shortcuts: not set up yet",
            facts.rules?.line ?? "Rules: not set up yet",
            facts.style?.line ?? "Style: not set up yet",
            facts.systemSpacing?.diagnosticsLine ?? "System spacing: not read",
            "Displays: \(facts.displays), notch: \(facts.notch ? "yes" : "no"), "
                + "\(facts.zones?.rememberedDisplays ?? facts.settings.menuBar.displays.count) remembered, "
                + "items moved from the notch: \(hiding.moveFromNotch ? "on" : "off")",
            "Last start: \(lastStart)",
            "Data files set aside: \(facts.setAsideFiles)",
            "Accessibility: \(describe(facts.permissions[.accessibility]))",
            "Screen Recording: \(describe(facts.permissions[.screenRecording]))",
            "Location: \(describe(facts.permissions[.location]))",
            "Bluetooth: \(describe(facts.permissions[.bluetooth]))",
            "Open at login: \(loginItem)",
            welcome.done
                ? "Welcome: done" : "Welcome: at step \(welcome.step.number) of \(WelcomeStep.allCases.count)",
            "Settings window section: \(facts.settings.settingsWindow.section.rawValue)",
        ]
        .joined(separator: "\n")
    }

    /// A permission's state in words; nil before NookBar read it.
    private static func describe(_ state: PermissionState?) -> String {
        switch state {
        case .granted: "granted"
        case .notDetermined: "not determined"
        case .denied: "denied"
        case .revoked: "revoked"
        case .restricted: "restricted"
        case .notNeeded: "not needed"
        case nil: "not read"
        }
    }
}
