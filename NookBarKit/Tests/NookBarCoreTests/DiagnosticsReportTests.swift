import Foundation
import NookBarCore
import Testing

@Suite("Diagnostics")
struct DiagnosticsReportTests {
    private let facts = DiagnosticsFacts(
        appVersion: "0.1", appBuild: "7", macOSVersion: "27.2 (26B123)", architecture: "arm64",
        interfaceLanguage: "vi", languageChoice: "system", scanner: .answered(milliseconds: 42), displays: 2,
        notch: true,
        settings: NookBarSettings(
            settingsWindow: SettingsWindowState(section: .about), welcome: WelcomeState(done: true, step: .settings)),
        previousSession: .endedAbnormally, setAsideFiles: 1,
        permissions: [.accessibility: .granted, .screenRecording: .revoked], loginItem: .notRegistered
    )

    @Test(
        "the summary gives versions, the scanner, displays, the last start, set-aside files, permissions, Open at login, the welcome and settings"
    )
    func content() {
        let lines = DiagnosticsReport.text(facts).split(separator: "\n").map(String.init)
        #expect(
            lines == [
                "NookBar 0.1 (7)",
                "macOS 27.2 (26B123), arm64",
                "Interface language: vi (choice: system)",
                "NookBarScanner: answered in 42 ms",
                "NookBarScanner Accessibility: no answer yet",
                "Menu bar: not read yet",
                "Layout: not decided yet",
                "Zones: not set up yet",
                "Hiding: icon nookbar, divider lines off, divider gap blank, collapse automatically on after 5 s",
                "Layout unsettled: no",
                "Saved layout: not set up yet",
                "New items go to: hidden",
                "Last arrangement: none",
                "Drags this session: 0",
                "Profiles: not set up yet",
                "Secondary bar: not set up yet",
                "Shortcuts: not set up yet",
                "Rules: not set up yet",
                "Style: not set up yet",
                "System spacing: not read",
                "Displays: 2, notch: yes, 0 remembered, items moved from the notch: off",
                "Last start: after an abnormal end",
                "Data files set aside: 1",
                "Accessibility: granted",
                "Screen Recording: revoked",
                "Location: not read",
                "Bluetooth: not read",
                "Open at login: not registered",
                "Welcome: done",
                "Settings window section: about",
            ])
    }

    @Test("R7.a: the displays' line counts the remembered displays and says whether items move from the notch")
    func displaysLine() throws {
        var remembered = facts
        remembered.settings.menuBar.moveFromNotch = true
        remembered.settings.menuBar.displays = DisplayRecords(
            [
                "5A1E0000-0000-4000-8000-00000000000A", "5A1E0000-0000-4000-8000-00000000000B",
                "00000000-0000-0000-0000-000000000003",
            ]
            .compactMap { DisplayKey(uuid: $0) }.map { DisplayRecord(display: $0) })
        let lines = DiagnosticsReport.text(remembered).split(separator: "\n").map(String.init)
        #expect(lines.contains("Displays: 2, notch: yes, 3 remembered, items moved from the notch: on"))
        // The zones' own count, with the records not yet written, wins over settings.json's.
        remembered.zones = ZoneDiagnostics(
            visibility: .collapsed, collapsed: .even(1080, width: 2560), mainDisplayWidth: 2560, rememberedDisplays: 4)
        #expect(DiagnosticsReport.text(remembered).contains("Displays: 2, notch: yes, 4 remembered"))
        #expect(!DiagnosticsReport.text(remembered).contains("5A1E0000"))
    }

    @Test("the scanner, the last start, permissions, Open at login and the welcome read the same way in every state")
    func states() {
        var other = facts
        other.scanner = .notAnswering
        other.previousSession = .clean
        other.notch = false
        other.permissions = [.accessibility: .denied, .screenRecording: .notDetermined]
        other.loginItem = .requiresApproval
        other.settings.welcome = WelcomeState(done: false, step: .permissions)
        let text = DiagnosticsReport.text(other)
        #expect(text.contains("NookBarScanner: not answering"))
        #expect(text.contains("Last start: clean"))
        #expect(text.contains("notch: no"))
        #expect(text.contains("Accessibility: denied"))
        #expect(text.contains("Screen Recording: not determined"))
        #expect(text.contains("Open at login: needs approval"))
        #expect(text.contains("Welcome: at step 2 of 4"))
        other.loginItem = .enabled
        #expect(DiagnosticsReport.text(other).contains("Open at login: enabled"))
        other.loginItem = .notFound
        other.permissions = [:]
        let unread = DiagnosticsReport.text(other)
        #expect(unread.contains("Open at login: not found"))
        #expect(unread.contains("Accessibility: not read"))
    }

    @Test(
        "the menu bar's last reading reads as counts, the decision and NookBarScanner's trust, and no decision while NookBarScanner is not answering"
    )
    func menuBar() {
        var reading = facts
        let scan = MenuBarReadingTests.thisMac
        reading.menuBar = MenuBarDiagnostics(
            reading: MenuBarReading(scan: scan, readAt: .now, readDate: Date()), decision: .hold([.unsettled]),
            scannerAnswering: true, scannerTrust: .trusted)
        let lines = DiagnosticsReport.text(reading).split(separator: "\n").map(String.init)
        #expect(lines.contains("NookBarScanner Accessibility: trusted"))
        #expect(
            lines.contains(
                "Menu bar: 13 items from 9 of 11 apps in 40 ms, complete; 7 of 7 named, 3 system, 0 by position, 3 NookBar's; zones: 0 always hidden, 0 hidden, 10 visible; outcomes: read 9, no-extras-bar 2; scanner trusted"
            ))
        #expect(lines.contains("Layout: hold: unsettled"))
        reading.menuBar.scannerAnswering = false
        reading.menuBar.scannerTrust = .notTrusted
        reading.menuBar.decision = .record
        let stale = DiagnosticsReport.text(reading)
        #expect(stale.contains("NookBarScanner Accessibility: not trusted"))
        #expect(stale.contains("; stale: NookBarScanner is not answering"))
        #expect(stale.contains("Layout: not decided while NookBarScanner is not answering"))
        #expect(!stale.contains("Layout: record"))
    }

    @Test(
        "the zones, their collapsed length, the hiding settings and an unsettled layout read as case names and numbers")
    func zones() {
        var zoned = facts
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        zoned.zones = ZoneDiagnostics(
            visibility: hiddenShown, collapsed: .even(1080, width: 2560), mainDisplayWidth: 2560)
        zoned.settings.menuBar = MenuBarSettings(
            iconStyle: .chevron, dividerLines: false, autoCollapse: false, autoCollapseDelay: 12, dividerGap: .arrow)
        zoned.settings.layoutUnsettled = true
        let lines = DiagnosticsReport.text(zoned).split(separator: "\n").map(String.init)
        #expect(
            lines.contains(
                "Zones: hidden shown, always hidden collapsed; collapsed length 1080 pt on a 2560 pt main display"))
        // R1.d of SPEC-FURL-2026-11-19-002: the gap beside the dividers reads by its case name.
        #expect(
            lines.contains(
                "Hiding: icon chevron, divider lines off, divider gap arrow, collapse automatically off after 12 s"))
        #expect(lines.contains("Layout unsettled: yes"))
    }

    @Test("R5 of SPEC-FURL-2026-11-20-001: an uneven pair reads with both lengths and the windows' display width")
    func unevenZones() {
        var zoned = facts
        zoned.zones = ZoneDiagnostics(
            visibility: .collapsed,
            collapsed: CollapsedPair(
                dividerLength: 1080, extensionLength: 637, narrowestWidth: 1512, widestWidth: 2560),
            mainDisplayWidth: 2560)
        let lines = DiagnosticsReport.text(zoned).split(separator: "\n").map(String.init)
        #expect(
            lines.contains(
                "Zones: hidden collapsed, always hidden collapsed; collapsed lengths: divider 1080 pt, extension 637 pt, for displays 1512 to 2560 pt wide; windows on a 2560 pt display"
            ))
    }

    @Test("the menu bar lines hold no title or bundle of another app", .tags(.negative))
    func menuBarHoldsNoName() {
        var named = facts
        let scan = MenuBarScan(
            trusted: true,
            apps: [
                AppScan(
                    target: ScanTarget(
                        processIdentifier: 3, bundleIdentifier: "com.tinyspeck.slackmacgap", name: "Slack"),
                    outcome: .read)
            ],
            items: [
                ScannedItem(
                    reading: ItemReading(bundleIdentifier: "com.tinyspeck.slackmacgap", title: "Slack"),
                    appName: "Slack")
            ])
        named.menuBar = MenuBarDiagnostics(
            reading: MenuBarReading(scan: scan, readAt: .now, readDate: Date()), decision: .record)
        let text = DiagnosticsReport.text(named)
        #expect(text.contains("Menu bar: 1 item from 1 of 1 apps"))
        #expect(!text.contains("Slack"))
        #expect(!text.contains("tinyspeck"))
        #expect(!text.contains("com."))
        #expect(!text.contains("/"))
    }

    @Test("the summary holds no account name, host name or other app's bundle ID", .tags(.negative))
    func noNames() {
        let text = DiagnosticsReport.text(facts)
        #expect(!text.isEmpty)
        #expect(!text.contains(NSUserName()))
        #expect(!text.contains(ProcessInfo.processInfo.hostName))
        #expect(!text.contains("com."))
        #expect(!text.contains("/"))
    }

    @Test("the saved layout, the zone for new items, the last arrangement and the drags read as counts and case names")
    func layout() {
        var laidOut = facts
        laidOut.settings.menuBar.newItemZone = .alwaysHidden
        laidOut.layout = LayoutDiagnostics(
            saved: LayoutCounts(visible: 3, hidden: 2, alwaysHidden: 1, unplaced: 1),
            lastArrangement: "settings, done after 1 drag", dragsThisSession: 1)
        let lines = DiagnosticsReport.text(laidOut).split(separator: "\n").map(String.init)
        #expect(lines.contains("Saved layout: 3 visible, 2 hidden, 1 always hidden, 1 unplaced"))
        #expect(lines.contains("New items go to: always-hidden"))
        #expect(lines.contains("Last arrangement: settings, done after 1 drag"))
        #expect(lines.contains("Drags this session: 1"))
        laidOut.layout = LayoutDiagnostics()
        #expect(DiagnosticsReport.text(laidOut).contains("Saved layout: none\n"))
    }

    @Test("the profiles' line gives counts and case names, never a profile's name (R9.b of slice 8)")
    func profilesLine() {
        var other = facts
        other.profiles = ProfileDiagnostics(
            count: 3, activeLocked: true, switching: false, mode: .focusMode, focusFilterReturn: false)
        let lines = DiagnosticsReport.text(other).split(separator: "\n").map(String.init)
        #expect(lines.contains("Profiles: 3, active locked, switching no, mode focus-mode, Focus filter return none"))
        let index = lines.firstIndex { $0.hasPrefix("Profiles:") }
        #expect(index.map { lines[$0 - 1].hasPrefix("Drags this session:") } == true)
    }

    @Test("the rules' line counts rules after the shortcuts, and Location and Bluetooth follow Screen Recording (R8.f)")
    func rulesLine() {
        var other = facts
        other.rules = RuleDiagnostics(rules: 3, enabled: 2, notApproved: 1, waiting: 1, leases: 1)
        other.permissions[.location] = .notNeeded
        other.permissions[.bluetooth] = .restricted
        let lines = DiagnosticsReport.text(other).split(separator: "\n").map(String.init)
        let index = lines.firstIndex(of: "Rules: 3, enabled 2, not approved 1, waiting 1, leases 1")
        #expect(index.map { lines[$0 - 1].hasPrefix("Shortcuts:") } == true)
        let location = lines.firstIndex(of: "Location: not needed")
        #expect(
            location.map { lines[$0 - 1].hasPrefix("Screen Recording:") && lines[$0 + 1] == "Bluetooth: restricted" }
                == true)
    }

    @Test("R7.f: the style's line gives kinds and counts after the rules, and says off with no style")
    func styleLine() {
        var other = facts
        other.style = StyleDiagnostics(on: true, fill: .solid, perDisplay: false, overlays: 2, displays: 2, hidden: 0)
        let lines = DiagnosticsReport.text(other).split(separator: "\n").map(String.init)
        let index = lines.firstIndex(of: "Style: on, fill solid, per-display off, overlays 2 of 2 displays, hidden 0")
        #expect(index.map { lines[$0 - 1].hasPrefix("Rules:") } == true)
        other.style = StyleDiagnostics(on: false, fill: .none, perDisplay: false, overlays: 0, displays: 2, hidden: 0)
        #expect(DiagnosticsReport.text(other).split(separator: "\n").contains("Style: off"))
    }

    @Test("R4.a, R4.c of slice 13: the system spacing's line follows the style's, with numbers or macOS default")
    func systemSpacingLine() {
        var other = facts
        other.systemSpacing = SpacingReading()
        var lines = DiagnosticsReport.text(other).split(separator: "\n").map(String.init)
        let index = lines.firstIndex(of: "System spacing: macOS default and macOS default")
        #expect(index.map { lines[$0 - 1].hasPrefix("Style") } == true)
        other.systemSpacing = SpacingReading(spacing: 30)
        lines = DiagnosticsReport.text(other).split(separator: "\n").map(String.init)
        #expect(lines.contains("System spacing: 16 and macOS default"))
    }

    @Test("the layout lines name no key of the saved layout (R9.c)", .tags(.negative))
    func layoutHoldsNoKey() {
        let profile = Profile(
            name: "Everyday", arrangement: Arrangement(visible: [ItemKey(text: "com.example.notes")!]))
        var laidOut = facts
        laidOut.layout = LayoutDiagnostics(saved: LayoutCounts(profile), lastArrangement: "restore, done after 0 drags")
        let text = DiagnosticsReport.text(laidOut)
        #expect(text.contains("Saved layout: 1 visible, 0 hidden, 0 always hidden, 0 unplaced"))
        #expect(!text.contains("com."))
        #expect(!text.contains("notes"))
        #expect(!text.contains("Everyday"))
    }

    @Test("the secondary bar's line gives numbers and case names only (R7.c)")
    func secondaryBarLine() {
        var other = facts
        other.secondaryBar = SecondaryBarDiagnostics(
            pictures: false, spacers: 2, groups: 1, members: 3, widgets: 1, lastClick: .refused(.noAccessibility))
        #expect(
            DiagnosticsReport.text(other).contains(
                "Secondary bar: pictures off, 2 spacers, 1 groups with 3 members, 1 widgets, last click refused no-accessibility"
            ))
        other.secondaryBar = SecondaryBarDiagnostics(pictures: true, lastClick: .clicked(.menuClosed))
        #expect(
            DiagnosticsReport.text(other).contains(
                "Secondary bar: pictures on, 0 spacers, 0 groups with 0 members, 0 widgets, last click clicked menu-closed"
            ))
        other.secondaryBar = SecondaryBarDiagnostics()
        #expect(DiagnosticsReport.text(other).contains("widgets, last click none"))
    }
}
