import Foundation
import NookBarCore
import Testing

/// The rule log, the rows' states and the diagnostics line of slice 9 (R1, R7, R8).
@Suite("Rule log")
struct RuleLogTests {
    let rule = unwrapped(UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func entry(_ secondsAgo: Double, _ outcome: RuleOutcome = .showedZone(.hidden, seconds: 10)) -> RuleLogEntry {
        RuleLogEntry(date: now.addingTimeInterval(-secondsAgo), rule: rule, outcome: outcome)
    }

    @Test("the newest entry comes first, and the 201st pushes the oldest out (R8.c)")
    func limit() {
        var log = RuleLog()
        for index in 0..<201 {
            log.add(entry(Double(201 - index)), now: now)
        }
        #expect(log.entries.count == 200)
        #expect(log.entries.first?.date == now.addingTimeInterval(-1))
        #expect(log.entries.last?.date == now.addingTimeInterval(-200))
    }

    @Test("an entry older than 30 days is dropped (R8.c)", .tags(.negative))
    func age() {
        var log = RuleLog(entries: [entry(31 * 24 * 3600), entry(29 * 24 * 3600)])
        log.add(entry(0), now: now)
        #expect(log.entries.map(\.date) == [now, now.addingTimeInterval(-29 * 24 * 3600)])
    }

    @Test("each outcome is written with the tokens R8 lists, the date in ISO 8601 to the second")
    func tokens() throws {
        let cases: [(RuleOutcome, NSDictionary)] = [
            (
                .showedZone(.alwaysHidden, seconds: 10),
                ["outcome": "showed-zone", "zone": "always-hidden", "seconds": 10]
            ),
            (.showedZone(.hidden, seconds: nil), ["outcome": "showed-zone", "zone": "hidden"]),
            (.showedItem(seconds: 30), ["outcome": "showed-item", "seconds": 30]),
            (.heldZone(.hidden), ["outcome": "held-zone", "zone": "hidden"]),
            (.heldItem, ["outcome": "held-item"]),
            (.switchedProfile, ["outcome": "switched-profile"]),
            (.revertedProfile, ["outcome": "reverted-profile"]),
            (.skipped(.notApproved), ["outcome": "skipped", "reason": "not-approved"]),
            (.skipped(.needsLocation), ["outcome": "skipped", "reason": "needs-location"]),
            (.skipped(.identityUnstable), ["outcome": "skipped", "reason": "identity-unstable"]),
            (.failed(.itemNotFound), ["outcome": "failed", "reason": "item-not-found"]),
            (.failed(.profileRefused), ["outcome": "failed", "reason": "profile-refused"]),
        ]
        for (outcome, fields) in cases {
            let data = try JSONEncoder().encode(entry(0, outcome))
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
            let written = NSMutableDictionary(dictionary: object)
            #expect(written["date"] as? String == "2027-01-15T08:00:00Z")
            #expect(written["rule"] as? String == "00000000-0000-4000-8000-000000000001")
            written.removeObjects(forKeys: ["date", "rule"])
            #expect(written == fields)
            #expect(try JSONDecoder().decode(RuleLogEntry.self, from: data) == entry(0, outcome))
        }
    }

    @Test("an entry this build cannot read is dropped, the rest kept newest first", .tags(.negative))
    func lossy() throws {
        let text = #"""
            {"entries": [
              {"date": "2027-01-15T07:00:00Z", "rule": "00000000-0000-4000-8000-000000000001", "outcome": "switched-profile"},
              {"date": "2027-01-15T08:00:00Z", "rule": "00000000-0000-4000-8000-000000000001", "outcome": "danced"},
              {"date": "yesterday", "rule": "00000000-0000-4000-8000-000000000001", "outcome": "switched-profile"},
              {"date": "2027-01-15T08:00:00Z", "rule": "00000000-0000-4000-8000-000000000001", "outcome": "skipped", "reason": "not-approved"}
            ]}
            """#
        let log = try JSONDecoder().decode(RuleLog.self, from: Data(text.utf8))
        #expect(log.entries.map(\.outcome) == [.skipped(.notApproved), .switchedProfile])
    }

    @Test("an entry names no rule, item, network, device or command (R8.d, R8.e)", .tags(.negative))
    func noNames() throws {
        let text = String(
            decoding: try JSONEncoder().encode(RuleLog(entries: [entry(0, .showedItem(seconds: 10))])), as: UTF8.self)
        #expect(
            Set(text.compactMap(\.asciiValue)).isSubset(of: Set("{}[]\":,-0123456789abcdefghijklmnopqrstuvwxyzTZ".utf8))
        )
        #expect(!text.contains("Home-5G"))
    }
}

@Suite("Rule rows")
struct RuleStatusTests {
    private typealias Fixture = SecondaryBarFixture

    func rule(_ trigger: RuleTrigger, _ action: RuleAction = .showZone(.hidden, seconds: 10), enabled: Bool = true)
        -> Rule
    {
        Rule(name: "Rule", isEnabled: enabled, trigger: trigger, action: action)
    }

    func status(
        _ rule: Rule, approved: Bool = true, granted: Set<Permission> = [], hasBattery: Bool? = true,
        reading: MenuBarReading? = SecondaryBarFixture.reading(), profiles: Set<UUID> = []
    ) -> RuleStatus {
        RuleStatus.of(
            rule, approved: approved, granted: granted, hasBattery: hasBattery,
            placement: { ItemPlacement.of($0, in: reading) }, profiles: profiles)
    }

    @Test("each row says what keeps its rule from acting, in R1's order")
    func states() {
        let shell = rule(.shellCommand(ShellCheck(command: "true", intervalSeconds: 60)))
        #expect(status(shell, approved: false) == .notApproved)
        #expect(status(shell) == .active)
        #expect(status(rule(.wifiJoined(networkName: "Office"))) == .needs(.location))
        #expect(status(rule(.wifiJoined(networkName: "Office")), granted: [.location]) == .active)
        #expect(status(rule(.bluetoothConnected(nameContains: nil))) == .needs(.bluetooth))
        #expect(status(rule(.batteryBelow(percent: 20)), hasBattery: false) == .noBattery)
        #expect(status(rule(.batteryBelow(percent: 20)), hasBattery: nil) == .active)
        let profile = UUID()
        #expect(status(rule(.powerAdapter(connected: true), .switchProfile(profile))) == .profileNotFound)
        #expect(status(rule(.powerAdapter(connected: true), .switchProfile(profile)), profiles: [profile]) == .active)
        #expect(status(rule(.powerAdapter(connected: true)), enabled: false) == .off)
        // Slice 14 watches icons: an icon rule needs Screen Recording (R2.c of SPEC-FURL-2026-11-10-005).
        let icon = rule(.iconChanged(item: Fixture.key("h1"), intervalSeconds: 60))
        #expect(status(icon) == .needs(.screenRecording))
        #expect(status(icon, granted: [.screenRecording]) == .active)
    }

    @Test(
        "an AppleScript rule reads Not approved, then follows Automation's last answer; no answer yet is Active (R3, R3.d of SPEC-FURL-2026-11-10-006)"
    )
    func appleScriptStates() {
        let script = rule(
            .appleScript(AppleScriptCheck(target: "com.apple.Music", script: "true", intervalSeconds: 60)))
        func status(_ approved: Bool, _ answer: AutomationState?) -> RuleStatus {
            RuleStatus.of(
                script, approved: approved, granted: [], hasBattery: true,
                placement: { ItemPlacement.of($0, in: SecondaryBarFixture.reading()) }, profiles: [],
                automation: { $0 == "com.apple.Music" ? answer : nil })
        }
        #expect(status(false, .denied) == .notApproved)
        #expect(status(true, nil) == .active)
        #expect(status(true, .granted) == .active)
        #expect(status(true, .denied) == .needsAutomation)
        #expect(status(true, .notAsked) == .needsAutomation)
        #expect(RuleStatus.needsAutomation.isWaiting)
        #expect(!RuleStatus.active.isWaiting)
    }

    func status(_ rule: Rule, enabled: Bool) -> RuleStatus {
        var rule = rule
        rule.isEnabled = enabled
        return status(rule)
    }

    @Test("a Show item rule waits while its item may be one known only by position (R7.f)")
    func waiting() {
        let showStats = rule(.powerAdapter(connected: true), .showItem(Fixture.key("stats"), seconds: 10))
        // The fixture holds an item with no bundle, which may be it.
        #expect(status(showStats) == .waitingForStableName)
        #expect(status(showStats, reading: nil) == .waitingForStableName)
        #expect(status(rule(.powerAdapter(connected: true), .showItem(Fixture.key("h1"), seconds: 10))) == .active)
        #expect(status(rule(.powerAdapter(connected: true)), reading: nil) == .active)
    }

    @Test("R2.d of slice 14: an icon rule waits while its item may be one known only by position", .tags(.negative))
    func iconWaiting() {
        let watchStats = rule(.iconChanged(item: Fixture.key("stats"), intervalSeconds: 60))
        #expect(status(watchStats, granted: [.screenRecording]) == .waitingForStableName)
        #expect(status(watchStats, granted: [.screenRecording], reading: nil) == .waitingForStableName)
        let watchH1 = rule(.iconChanged(item: Fixture.key("h1"), intervalSeconds: 60))
        #expect(status(watchH1, granted: [.screenRecording]) == .active)
    }

    @Test("an item is placed, waits for a name, or is not found, by the last full reading (R7, R7.h)")
    func placement() {
        let full = Fixture.reading()
        #expect(ItemPlacement.of(Fixture.key("x"), in: full) == .placed(.alwaysHidden))
        #expect(ItemPlacement.of(Fixture.key("h2"), in: full) == .placed(.hidden))
        #expect(ItemPlacement.of(Fixture.key("a"), in: full) == .placed(.visible))
        #expect(ItemPlacement.of(Fixture.key("stats"), in: full) == .unstable)
        #expect(ItemPlacement.of(Fixture.key("stats"), in: nil) == .unstable)
        let named = Fixture.reading(Fixture.items.filter { $0.reading.bundleIdentifier != nil })
        #expect(ItemPlacement.of(Fixture.key("stats"), in: named) == .missing)
        // Two items of one app with no name between them are known only by position, with their bundle.
        let twins = Fixture.reading(
            named.items + [
                Fixture.item("com.example.stats", x: 870), Fixture.item("com.example.stats", x: 880),
            ])
        #expect(ItemPlacement.of(Fixture.key("stats"), in: twins) == .unstable)
        #expect(ItemPlacement.of(Fixture.key("other"), in: twins) == .missing)
    }

    @Test(
        "RULE-15, R4.c: on macOS 26 a Control Center item known only by its position may be the rule's item, so the rule waits",
        .tags(.negative))
    func systemBundleItemsKnownByPositionWait() throws {
        let named = Fixture.items.filter { $0.reading.bundleIdentifier != nil }
        let items =
            named + [
                Fixture.item("com.apple.controlcenter", x: 900, identifier: "com.apple.menuextra.wifi"),
                Fixture.item("com.apple.controlcenter", x: 930),
            ]
        let reading = MenuBarReading(
            scan: MenuBarScan(trusted: true, apps: [], items: items), readAt: .now,
            readDate: Date(timeIntervalSince1970: 1_800_000_000), macOS26: true)
        let focus = try #require(
            ItemKey(bundleIdentifier: "com.apple.controlcenter", name: "com.apple.menuextra.focus"))
        #expect(ItemPlacement.of(focus, in: reading) == .unstable)
        #expect(ItemPlacement.of(Fixture.key("other"), in: reading) == .missing)
    }

    @Test("a reading without NookBar's dividers places nothing", .tags(.negative))
    func noDividers() {
        let bare = Fixture.reading(Fixture.items.filter { $0.reading.bundleIdentifier != Fixture.own })
        #expect(ItemPlacement.of(Fixture.key("h1"), in: bare) == .unstable)
    }

    @Test("the diagnostics line counts rules, never names them (R8.f)")
    func diagnostics() {
        let line = RuleDiagnostics(rules: 3, enabled: 2, notApproved: 1, waiting: 1, leases: 1).line
        #expect(line == "Rules: 3, enabled 2, not approved 1, waiting 1, leases 1")
        #expect(RuleStatus.needs(.location).isWaiting)
        #expect(RuleStatus.waitingForStableName.isWaiting)
        #expect(!RuleStatus.notApproved.isWaiting)
    }
}
