import Foundation
import Testing

/// Logs show only counts, durations, enum cases, versions and error domains with codes in public (DIAG-03). Numbers
/// and booleans need no privacy argument: the unified log shows them by default and redacts strings.
@Suite("Log privacy")
struct LogPrivacyTests {
    /// The string expressions code may log in public, each with why it holds nothing personal.
    static let allowed: [String: String] = [
        "version": "NookBarScanner's version, which NookBar's own build sets",
        "NookBarLog.describe(error)": "an error's domain and code, never its message",
        "marker": "Debug only: the random letters `make smoke` passes to find the redaction check (DIAG-04)",
        "canary": "Debug only: logged in public only with -NookBarLogCanaryPublic YES, to see smoke fail (DIAG-04)",
        "permission.rawValue": "a Permission case's name, such as screen-recording",
        "state.rawValue": "a PermissionState case's name, such as revoked",
        "helperEnd.rawValue": "a PermissionsModel.HelperEnd case's name, such as no-system-settings",
        "reason.rawValue":
            "an AppRestarter.Reason case's text: for a new interface language, for screen-recording or for accessibility",
        "status.rawValue": "a LoginItemStatus case's name, such as requires-approval",
        "trigger.rawValue": "a ScanTrigger case's name, such as apps-launched",
        "button.rawValue": "a ClickButton case's name: left or right",
        "scanLine":
            "MenuBarReading.logLine: counts and case names only, never a name, title or bundle (MenuBarReadingTests)",
        "zoneLine": "ZoneEvent.logLine: ControlItem case names and numbers only (ZoneEventLogTests)",
        "shieldLine": "PressShield.logLine: ControlItem case names and whole points only (PressShieldTests)",
        "barLine":
            "BarEvent.logLine: counts and case names only, never a key, a name or a bundle (SecondaryBarEventLogTests)",
        "layoutLine":
            "LayoutEvent.logLine: counts, numbers and case names only, never a key, a name or a bundle (LayoutEventLogTests)",
        "signalName": "TerminationSignal.name(of:): SIGTERM, SIGHUP or SIGINT",
        "shortcutLine":
            "ShortcutEvent.logLine: case names, counts and milliseconds only, never keys or an item (ShortcutsControllerTests)",
        "actionName": "ShortcutAction.logName: a case name, `item` for every item's shortcut (ShortcutRulesTests)",
        "latencyLine": "LatencySummary.line(for:label:): an action's case name and numbers only (HotkeyLatencyTests)",
        "searchLine":
            "QuickSearchEvent.logLine: a count or a close reason, never the query or a row (QuickSearchControllerTests)",
        "profileLine":
            "ProfileEvent.logLine: case names and counts only, never a profile's name, symbol or key (ProfilesControllerTests)",
        "ruleLine":
            "RulesEvent.logLine: case names, counts and exit codes only, never a rule's name, an item, a network, a device, a bundle or a command (RulesEventLogTests)",
        "command.kind.rawValue": "a Command.Kind case's name, such as toggle: never a link's profile or item name",
        "pressLine":
            "PressOutcome.logLine: the press's outcome in case names and an AXError number, never an item (ClickDelegatorTests)",
        "readingLine":
            "DelegatedClick.ReadingNote.logLine: a reading's outcome as a case name, a display's place and an x in whole points, never an item (DelegatedClickOnAnyDisplayTests, ClickDelegatorTests)",
        "checkLine":
            "EventDragger.checkLine: a distance in whole points and yes or no, never a point or an item (EventDraggerTests)",
        "spacingLine":
            "SpacingEvent.logLine: the two numbers or an error's domain and code, nothing else (SystemSpacingTests)",
        "commandLine":
            "CommandEvent.logLine: a command's kind, source and result in case names, never an item's or a profile's name or a link's text (CommandResultTests, CommandRouterTests)",
        "styleLine":
            "StyleEvent.logLine: counts, case names and a display's place only, never a display's name or UUID, a colour or a path (StyleEventLogTests)",
        "startLine": "StyleBench's first line (Debug and measure builds): a count and yes or no",
        "benchLine": "StyleBench's line (Debug and measure builds): a display's place, its rate and milliseconds only",
    ]

    @Test("the scanner finds what a line logs in public, nested calls included")
    func scannerFindsExpressions() {
        let found = SourceScan.publicInterpolations(
            in: """
                log.notice("a \\(count) b \\(title, privacy: .public)")
                log.error("c \\(String(describing: error), privacy: .public) d \\(name, privacy: .private)")
                log.notice("e \\(f(g(x)), privacy: .public(mask: .hash))")
                """)
        #expect(found.map(\.expression) == ["title", "String(describing: error)", "f(g(x))"])
        #expect(found.map(\.line) == [1, 2, 3])
    }

    @Test("no code logs a string in public unless the allow-list says why it is safe", .tags(.negative))
    func onlyAllowedExpressions() throws {
        var problems: [String] = []
        for file in try SourceScan.files() {
            for found in SourceScan.publicInterpolations(in: file.text) where Self.allowed[found.expression] == nil {
                problems.append("\(file.path):\(found.line): \(found.expression)")
            }
        }
        #expect(
            problems.isEmpty,
            "Log these private, or as NookBarLog.describe(error):\n\(problems.joined(separator: "\n"))")
    }
}

/// NookBar makes no network connection of its own: no analytics, crash upload or update check (DIAG-05).
@Suite("No network")
struct NetworkBoundaryTests {
    @Test("the scanner finds network APIs", .tags(.negative))
    func scannerFindsNetworkCode() {
        #expect(SourceScan.networkAPIs(in: "let session = URLSession.shared") == ["URLSession"])
        #expect(
            SourceScan.networkAPIs(in: "import Network\nlet c = NWConnection(host: h, port: p, using: .tcp)") == [
                "import Network", "NWConnection",
            ])
        #expect(SourceScan.networkAPIs(in: "let url = URL(fileURLWithPath: path)").isEmpty)
    }

    @Test("no source file names a network API")
    func noNetworkCode() throws {
        var problems: [String] = []
        for file in try SourceScan.files() {
            problems += SourceScan.networkAPIs(in: file.text).map { "\(file.path): \($0)" }
        }
        #expect(try SourceScan.files().count >= 30)
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }
}
