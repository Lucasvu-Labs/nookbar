/// Whether NookBarScanner answered the version handshake at launch, and how fast.
public enum ScannerHealth: Equatable, Sendable {
    case notAsked
    case answered(milliseconds: Int)
    case notAnswering
}

/// What Copy Diagnostics reports (DIAG-01): versions, counts, booleans and enum cases, never a name, title, path or
/// another app's bundle ID. Each slice adds its facts: slice 2 the permission states, Open at login and the welcome;
/// later ones such as item counts per zone.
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

    public init(
        appVersion: String, appBuild: String, macOSVersion: String, architecture: String, interfaceLanguage: String,
        languageChoice: String, scanner: ScannerHealth, displays: Int, notch: Bool, settings: NookBarSettings,
        previousSession: PreviousSession, setAsideFiles: Int, permissions: [Permission: PermissionState],
        loginItem: LoginItemStatus
    ) {
        self.permissions = permissions
        self.loginItem = loginItem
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
        return [
            "NookBar \(facts.appVersion) (\(facts.appBuild))",
            "macOS \(facts.macOSVersion), \(facts.architecture)",
            "Interface language: \(facts.interfaceLanguage) (choice: \(facts.languageChoice))",
            "NookBarScanner: \(scanner)",
            "Displays: \(facts.displays), notch: \(facts.notch ? "yes" : "no")",
            "Last start: \(lastStart)",
            "Data files set aside: \(facts.setAsideFiles)",
            "Accessibility: \(describe(facts.permissions[.accessibility]))",
            "Screen Recording: \(describe(facts.permissions[.screenRecording]))",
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
        case nil: "not read"
        }
    }
}
