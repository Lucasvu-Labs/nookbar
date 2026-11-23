import Foundation
import NookBarCore
import Testing

/// The rule engine of slice 9 (R1 to R4, R9): what each event fires, once per change.
@Suite("Rule engine")
struct RuleEngineTests {
    let calendar = TimeWindowTests.hanoi
    let now = TimeWindowTests.date(9, 12)

    func rule(_ trigger: RuleTrigger, enabled: Bool = true, id: Int = 1) -> Rule {
        Rule(
            id: unwrapped(UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", id))), name: "Rule \(id)",
            isEnabled: enabled, trigger: trigger, action: .showZone(.hidden, seconds: 10))
    }

    func names(_ fired: [Rule]) -> [String] {
        fired.map(\.name)
    }

    @Test("an app that comes to the front fires once; the same app again does not (R2.a)")
    func appActivated() {
        var engine = RuleEngine(rules: [rule(.appActivated(bundleIdentifier: "com.apple.finder"))])
        #expect(engine.receive(.appsBaseline(frontmost: "com.apple.Safari"), at: now, calendar: calendar).isEmpty)
        #expect(names(engine.receive(.app(.activated("com.apple.finder")), at: now, calendar: calendar)) == ["Rule 1"])
        #expect(engine.receive(.app(.activated("com.apple.finder")), at: now, calendar: calendar).isEmpty)
        #expect(engine.receive(.app(.activated("com.apple.Safari")), at: now, calendar: calendar).isEmpty)
        #expect(names(engine.receive(.app(.activated("com.apple.finder")), at: now, calendar: calendar)) == ["Rule 1"])
    }

    @Test("the app in front when the source starts is a baseline (R2.h)", .tags(.negative))
    func appBaseline() {
        var engine = RuleEngine(rules: [rule(.appActivated(bundleIdentifier: "com.apple.finder"))])
        #expect(engine.receive(.appsBaseline(frontmost: "com.apple.finder"), at: now, calendar: calendar).isEmpty)
        #expect(engine.receive(.app(.activated("com.apple.finder")), at: now, calendar: calendar).isEmpty)
    }

    @Test("a quit rule fires only for its app; launches fire launch rules (R2.b)", .tags(.negative))
    func appQuitAndLaunch() {
        var engine = RuleEngine(rules: [
            rule(.appQuit(bundleIdentifier: "com.apple.finder"), id: 1),
            rule(.appLaunched(bundleIdentifier: "com.apple.finder"), id: 2),
        ])
        #expect(engine.receive(.app(.quit("com.apple.Safari")), at: now, calendar: calendar).isEmpty)
        #expect(names(engine.receive(.app(.quit("com.apple.finder")), at: now, calendar: calendar)) == ["Rule 1"])
        #expect(names(engine.receive(.app(.launched("com.apple.finder")), at: now, calendar: calendar)) == ["Rule 2"])
    }

    @Test("a disabled rule never fires (R2.g)", .tags(.negative))
    func disabled() {
        var engine = RuleEngine(rules: [rule(.appLaunched(bundleIdentifier: "com.apple.finder"), enabled: false)])
        #expect(engine.receive(.app(.launched("com.apple.finder")), at: now, calendar: calendar).isEmpty)
    }

    @Test("the battery fires once when it falls below its threshold (R2.c)")
    func battery() {
        var engine = RuleEngine(rules: [rule(.batteryBelow(percent: 20))])
        func level(_ percent: Int) -> [String] {
            names(
                engine.receive(
                    .power(PowerReading(batteryPercent: percent, onAdapter: false)), at: now, calendar: calendar))
        }
        #expect(level(21) == [])
        #expect(level(19) == ["Rule 1"])
        #expect(level(18) == [])
        #expect(level(25) == [])
        #expect(level(19) == ["Rule 1"])
    }

    @Test("a level already below the threshold at the start fires nothing (R2.d)", .tags(.negative))
    func batteryBaseline() {
        var engine = RuleEngine(rules: [rule(.batteryBelow(percent: 20))])
        let low = PowerReading(batteryPercent: 15, onAdapter: false)
        #expect(engine.receive(.power(low), at: now, calendar: calendar).isEmpty)
        #expect(
            engine.receive(.power(PowerReading(batteryPercent: 14, onAdapter: false)), at: now, calendar: calendar)
                .isEmpty)
    }

    @Test("a Mac without a battery never fires a battery rule (R2.f)", .tags(.negative))
    func noBattery() {
        var engine = RuleEngine(rules: [rule(.batteryBelow(percent: 20))])
        for adapter in [true, false, true] {
            #expect(
                engine.receive(
                    .power(PowerReading(batteryPercent: nil, onAdapter: adapter)), at: now, calendar: calendar
                )
                .isEmpty)
        }
    }

    @Test("plugging the adapter in fires the connect rule once, unplugging the other (R2.e)")
    func adapter() {
        var engine = RuleEngine(rules: [
            rule(.powerAdapter(connected: true), id: 1), rule(.powerAdapter(connected: false), id: 2),
        ])
        func adapter(_ on: Bool) -> [String] {
            names(engine.receive(.power(PowerReading(batteryPercent: 50, onAdapter: on)), at: now, calendar: calendar))
        }
        #expect(adapter(false) == [])
        #expect(adapter(true) == ["Rule 1"])
        #expect(adapter(true) == [])
        #expect(adapter(false) == ["Rule 2"])
    }

    @Test("joining the network fires once; a drop shorter than 10 s is roaming (R3.a)")
    func wifiRoaming() {
        var engine = RuleEngine(rules: [rule(.wifiJoined(networkName: "Office"))])
        #expect(engine.receive(.wifi("Home"), at: now, calendar: calendar).isEmpty)
        #expect(names(engine.receive(.wifi("Office"), at: now, calendar: calendar)) == ["Rule 1"])
        #expect(engine.receive(.wifi("Office"), at: now, calendar: calendar).isEmpty)
        #expect(engine.receive(.wifi(nil), at: now, calendar: calendar).isEmpty)
        #expect(engine.receive(.wifi("Office"), at: now.addingTimeInterval(4), calendar: calendar).isEmpty)
    }

    @Test("leaving for more than 10 s and coming back fires again; the first reading is a baseline (R3.f)")
    func wifiBaselineAndRejoin() {
        var engine = RuleEngine(rules: [rule(.wifiJoined(networkName: "Office"))])
        #expect(engine.receive(.wifi("Office"), at: now, calendar: calendar).isEmpty)
        #expect(engine.receive(.wifi(nil), at: now, calendar: calendar).isEmpty)
        #expect(
            names(engine.receive(.wifi("Office"), at: now.addingTimeInterval(30), calendar: calendar)) == ["Rule 1"])
    }

    @Test("another network's name never fires the rule", .tags(.negative))
    func wifiOtherNetwork() {
        var engine = RuleEngine(rules: [rule(.wifiJoined(networkName: "Office"))])
        _ = engine.receive(.wifi(nil), at: now, calendar: calendar)
        #expect(engine.receive(.wifi("office"), at: now, calendar: calendar).isEmpty)
        #expect(engine.receive(.wifi("Office 5G"), at: now, calendar: calendar).isEmpty)
    }

    @Test("a device whose name holds the text fires once; Any device fires for every device (R3.c)")
    func bluetooth() {
        var engine = RuleEngine(rules: [
            rule(.bluetoothConnected(nameContains: "airpods"), id: 1),
            rule(.bluetoothConnected(nameContains: nil), id: 2),
        ])
        #expect(engine.receive(.bluetooth(.baseline([])), at: now, calendar: calendar).isEmpty)
        #expect(
            names(
                engine.receive(.bluetooth(.connected(id: "a1", name: "Anh's AirPods Pro")), at: now, calendar: calendar)
            )
                == ["Rule 1", "Rule 2"])
        #expect(
            names(engine.receive(.bluetooth(.connected(id: "k1", name: "Keyboard")), at: now, calendar: calendar))
                == ["Rule 2"])
        #expect(
            engine.receive(.bluetooth(.connected(id: "a1", name: "Anh's AirPods Pro")), at: now, calendar: calendar)
                .isEmpty)
        _ = engine.receive(.bluetooth(.disconnected(id: "a1")), at: now, calendar: calendar)
        #expect(
            names(
                engine.receive(.bluetooth(.connected(id: "a1", name: "Anh's AirPods Pro")), at: now, calendar: calendar)
            )
                == ["Rule 1", "Rule 2"])
    }

    @Test("a device connected when the source starts fires nothing (R3.d)", .tags(.negative))
    func bluetoothBaseline() {
        var engine = RuleEngine(rules: [rule(.bluetoothConnected(nameContains: "AirPods"))])
        _ = engine.receive(.bluetooth(.baseline(["a1"])), at: now, calendar: calendar)
        #expect(
            engine.receive(.bluetooth(.connected(id: "a1", name: "AirPods")), at: now, calendar: calendar).isEmpty)
    }

    @Test("a check that exits 0 fires once after one that did not, the first one too (R4.a)")
    func shell() {
        let shellRule = rule(.shellCommand(ShellCheck(command: "pgrep -x Slack", intervalSeconds: 300)))
        var engine = RuleEngine(rules: [shellRule])
        func check(_ ok: Bool) -> [String] {
            names(engine.receive(.shellChecked(rule: shellRule.id, succeeded: ok), at: now, calendar: calendar))
        }
        #expect(check(true) == ["Rule 1"])
        #expect(check(true) == [])
        #expect(check(false) == [])
        #expect(check(true) == ["Rule 1"])
    }

    @Test("a failing check never fires (R4.b)", .tags(.negative))
    func shellFailing() {
        let shellRule = rule(.shellCommand(ShellCheck(command: "false", intervalSeconds: 60)))
        var engine = RuleEngine(rules: [shellRule])
        for _ in 0..<3 {
            #expect(
                engine.receive(.shellChecked(rule: shellRule.id, succeeded: false), at: now, calendar: calendar).isEmpty
            )
        }
    }

    @Test(
        "an AppleScript check fires once when it turns true, the first one too, and again after a false one (R2.a, R2.b, R3.c of SPEC-FURL-2026-11-10-006)"
    )
    func appleScript() {
        let scriptRule = rule(
            .appleScript(AppleScriptCheck(target: "com.apple.Music", script: "true", intervalSeconds: 60)))
        let shellRule = rule(.shellCommand(ShellCheck(command: "true", intervalSeconds: 60)), id: 2)
        var engine = RuleEngine(rules: [scriptRule, shellRule])
        func check(_ ok: Bool) -> [String] {
            names(engine.receive(.appleScriptChecked(rule: scriptRule.id, succeeded: ok), at: now, calendar: calendar))
        }
        #expect(check(true) == ["Rule 1"])
        #expect(check(true) == [])
        #expect(check(false) == [])
        #expect(check(true) == ["Rule 1"])
        // A shell rule's ID gets nothing from an AppleScript check, nor a disabled AppleScript rule.
        #expect(
            engine.receive(.appleScriptChecked(rule: shellRule.id, succeeded: true), at: now, calendar: calendar)
                .isEmpty)
        var off = RuleEngine(rules: [rule(scriptRule.trigger, enabled: false)])
        #expect(
            off.receive(.appleScriptChecked(rule: scriptRule.id, succeeded: true), at: now, calendar: calendar).isEmpty)
    }

    @Test("a window fires once when it starts, and once only per occurrence (R9.a, R9.c)")
    func timeWindow() {
        let window = TimeWindow(startMinute: 9 * 60, endMinute: 17 * 60, weekdays: [2, 3, 4, 5, 6])
        var engine = RuleEngine(rules: [rule(.timeWindow(window))])
        #expect(engine.receive(.clock, at: TimeWindowTests.date(9, 8, 59), calendar: calendar).isEmpty)
        #expect(names(engine.receive(.clock, at: TimeWindowTests.date(9, 9, 30), calendar: calendar)) == ["Rule 1"])
        #expect(engine.receive(.clock, at: TimeWindowTests.date(9, 16), calendar: calendar).isEmpty)
        #expect(names(engine.receive(.clock, at: TimeWindowTests.date(10, 9), calendar: calendar)) == ["Rule 1"])
        #expect(
            engine.nextWindowStart(after: TimeWindowTests.date(10, 9), calendar: calendar)
                == TimeWindowTests.date(11, 9))
    }

    @Test("a change of time zone after the window fired does not fire it again (R9.e)", .tags(.negative))
    func timeZone() {
        let window = TimeWindow(startMinute: 9 * 60, endMinute: 17 * 60)
        var engine = RuleEngine(rules: [rule(.timeWindow(window))])
        #expect(names(engine.receive(.clock, at: TimeWindowTests.date(9, 9), calendar: calendar)) == ["Rule 1"])
        var tokyo = calendar
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        #expect(engine.receive(.clock, at: TimeWindowTests.date(9, 9, 30), calendar: tokyo).isEmpty)
    }

    @Test("a disabled window arms no timer (R9.f)", .tags(.negative))
    func disabledWindow() {
        let window = TimeWindow(startMinute: 9 * 60, endMinute: 17 * 60)
        var engine = RuleEngine(rules: [rule(.timeWindow(window), enabled: false)])
        #expect(engine.nextWindowStart(after: now, calendar: calendar) == nil)
        #expect(engine.receive(.clock, at: TimeWindowTests.date(9, 10), calendar: calendar).isEmpty)
    }

    @Test("a toggle keeps a rule's memory, a new trigger or a deletion drops it (R1.h)")
    func ruleChanges() {
        let check = ShellCheck(command: "pgrep -x Slack", intervalSeconds: 300)
        let shellRule = rule(.shellCommand(check))
        var engine = RuleEngine(rules: [shellRule])
        #expect(
            engine.receive(.shellChecked(rule: shellRule.id, succeeded: true), at: now, calendar: calendar).count == 1)
        var off = shellRule
        off.isEnabled = false
        engine.replaceRules([off])
        engine.replaceRules([shellRule])
        #expect(engine.receive(.shellChecked(rule: shellRule.id, succeeded: true), at: now, calendar: calendar).isEmpty)
        var changed = shellRule
        changed.trigger = .shellCommand(ShellCheck(command: "pgrep -x Mail", intervalSeconds: 300))
        engine.replaceRules([changed])
        #expect(
            engine.receive(.shellChecked(rule: shellRule.id, succeeded: true), at: now, calendar: calendar).count == 1)
    }

    @Test("a source that stops takes a new baseline when it starts again", .tags(.negative))
    func stoppedSource() {
        var engine = RuleEngine(rules: [rule(.bluetoothConnected(nameContains: nil))])
        _ = engine.receive(.bluetooth(.baseline([])), at: now, calendar: calendar)
        _ = engine.receive(.stopped(.bluetooth), at: now, calendar: calendar)
        // A connection before the new baseline is part of what was already so.
        #expect(engine.receive(.bluetooth(.connected(id: "a1", name: "AirPods")), at: now, calendar: calendar).isEmpty)
    }

    @Test("each trigger names its source and the permission it needs; rules need what they hold")
    func sourcesAndPermissions() {
        let set = RuleSet(rules: [
            rule(.wifiJoined(networkName: "Office"), enabled: false, id: 1),
            rule(.appQuit(bundleIdentifier: "com.apple.finder"), id: 2),
            rule(.timeWindow(TimeWindow(startMinute: 0, endMinute: 60)), id: 3),
        ])
        #expect(set.neededSources == [.apps, .clock])
        #expect(set.neededPermissions == [.location])
        #expect(RuleTrigger.bluetoothConnected(nameContains: nil).neededPermission == .bluetooth)
        let icon = RuleTrigger.iconChanged(item: ItemKey(text: "com.example.app")!, intervalSeconds: 60)
        #expect(icon.source == .icon)
        #expect(icon.neededPermission == .screenRecording)
    }

    @Test("R2.a of slice 14: an icon change fires its own enabled rule once, and no other", .tags(.negative))
    func iconChanged() throws {
        let key = try #require(ItemKey(text: "com.example.app"))
        let watched = Rule(
            id: UUID(), name: "W", isEnabled: true, trigger: .iconChanged(item: key, intervalSeconds: 60),
            action: .showZone(.hidden, seconds: 10))
        let off = Rule(
            id: UUID(), name: "O", isEnabled: false, trigger: .iconChanged(item: key, intervalSeconds: 60),
            action: .showZone(.hidden, seconds: 10))
        var engine = RuleEngine(rules: [watched, off])
        #expect(engine.receive(.iconChanged(rule: watched.id), at: .now, calendar: .current).map(\.id) == [watched.id])
        #expect(engine.receive(.iconChanged(rule: off.id), at: .now, calendar: .current).isEmpty)
    }

    @Test("SPEC-003 R1.a: step returns fired and ended transitions for stateful rules without firing on baseline")
    func statefulStepTransitions() throws {
        let studio = try #require(DisplayKey(uuid: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
        let builtIn = try #require(DisplayKey(uuid: "11111111-1111-1111-1111-111111111111"))
        let appRule = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000011")!, name: "Terminal",
            revertsWhenEnded: true, trigger: .appActivated(bundleIdentifier: "com.apple.Terminal"),
            action: .showZone(.hidden, seconds: 10))
        let displayRule = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000012")!, name: "Studio",
            revertsWhenEnded: true, trigger: .displayConnected(display: studio, name: "Studio"),
            action: .showZone(.hidden, seconds: 10))
        let darkRule = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000013")!, name: "Dark",
            revertsWhenEnded: true, trigger: .systemAppearance(dark: true),
            action: .showZone(.hidden, seconds: 10))
        var engine = RuleEngine(rules: [appRule, displayRule, darkRule])

        // Baselines fire nothing even when already matching, and if initially matching can end when leaving.
        #expect(engine.step(.appsBaseline(frontmost: "com.apple.Safari"), at: now, calendar: calendar) == .none)
        #expect(engine.step(.displays([builtIn]), at: now, calendar: calendar) == .none)
        #expect(engine.step(.appearance(dark: false), at: now, calendar: calendar) == .none)

        let appIn = engine.step(.app(.activated("com.apple.Terminal")), at: now, calendar: calendar)
        #expect(names(appIn.fired) == ["Terminal"] && appIn.ended.isEmpty)
        let appOut = engine.step(.app(.activated("com.apple.Safari")), at: now, calendar: calendar)
        #expect(appOut.fired.isEmpty && names(appOut.ended) == ["Terminal"])

        let plugIn = engine.step(.displays([builtIn, studio]), at: now, calendar: calendar)
        #expect(names(plugIn.fired) == ["Studio"] && plugIn.ended.isEmpty)
        let unplug = engine.step(.displays([builtIn]), at: now, calendar: calendar)
        #expect(unplug.fired.isEmpty && names(unplug.ended) == ["Studio"])

        let darkOn = engine.step(.appearance(dark: true), at: now, calendar: calendar)
        #expect(names(darkOn.fired) == ["Dark"] && darkOn.ended.isEmpty)
        let darkOff = engine.step(.appearance(dark: false), at: now, calendar: calendar)
        #expect(darkOff.fired.isEmpty && names(darkOff.ended) == ["Dark"])
    }

    @Test("SPEC-003 R1.b: Wi-Fi roaming deadline and Bluetooth disconnect with cached name fire and revert accurately")
    func wifiDeadlineAndBluetoothDisconnect() {
        let joinedHome = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000021")!, name: "HomeHold",
            revertsWhenEnded: true, trigger: .wifiJoined(networkName: "Home"),
            action: .showZone(.hidden, seconds: 10))
        let notHome = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000022")!, name: "AwayFromHome",
            revertsWhenEnded: true, trigger: .wifiNotMatching(networkName: "Home"),
            action: .showZone(.hidden, seconds: 10))
        let offline = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000023")!, name: "Offline",
            revertsWhenEnded: true, trigger: .wifiDisconnected,
            action: .showZone(.hidden, seconds: 10))
        let btDrop = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000024")!, name: "AirPodsLost",
            trigger: .bluetoothDisconnected(nameContains: "airpods"),
            action: .showZone(.hidden, seconds: 10))
        var engine = RuleEngine(rules: [joinedHome, notHome, offline, btDrop])

        #expect(engine.step(.wifi("Office"), at: now, calendar: calendar) == .none)
        let joined = engine.step(.wifi("Home"), at: now, calendar: calendar)
        #expect(names(joined.fired) == ["HomeHold"])

        // Brief drop under 10 s arms deadline, but rejoining Home within 4 s cancels it without firing Away/Offline.
        #expect(engine.step(.wifi(nil), at: now, calendar: calendar) == .none)
        #expect(engine.nextWifiDeadline == now.addingTimeInterval(RuleEngine.roamingGrace))
        #expect(engine.step(.wifi("Home"), at: now.addingTimeInterval(4), calendar: calendar) == .none)
        #expect(engine.nextWifiDeadline == nil)

        // Real drop reaching nextWifiDeadline fires AwayFromHome + Offline and ends HomeHold!
        #expect(engine.step(.wifi(nil), at: now.addingTimeInterval(10), calendar: calendar) == .none)
        let deadline = now.addingTimeInterval(10 + RuleEngine.roamingGrace)
        #expect(engine.nextWifiDeadline == deadline)
        let afterGrace = engine.step(.wifiGraceElapsed, at: deadline, calendar: calendar)
        #expect(names(afterGrace.fired) == ["AwayFromHome", "Offline"])
        #expect(names(afterGrace.ended) == ["HomeHold"])
        #expect(engine.nextWifiDeadline == nil)

        // Rejoining Home ends AwayFromHome + Offline and fires HomeHold again!
        let backHome = engine.step(.wifi("Home"), at: deadline.addingTimeInterval(5), calendar: calendar)
        #expect(names(backHome.fired) == ["HomeHold"])
        #expect(names(backHome.ended) == ["AwayFromHome", "Offline"])

        // Device already connected at baseline disconnects with its cached name -> fires AirPodsLost!
        #expect(engine.step(.bluetooth(.baseline(["aa:bb"])), at: now, calendar: calendar) == .none)
        let bt = engine.step(
            .bluetooth(.disconnected(id: "aa:bb", name: "Anh's AirPods Pro")), at: now, calendar: calendar)
        #expect(names(bt.fired) == ["AirPodsLost"])
    }

    @Test("SPEC-003 R1: timeWindow with revertsWhenEnded schedules nextWindowBoundary and ends at window end")
    func timeWindowBoundaryRevert() {
        let window = TimeWindow(startMinute: 9 * 60, endMinute: 17 * 60)
        let workRule = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000031")!, name: "WorkHours",
            revertsWhenEnded: true, trigger: .timeWindow(window),
            action: .showZone(.hidden, seconds: nil))
        var engine = RuleEngine(rules: [workRule])
        let start = TimeWindowTests.date(9, 9, 0)
        let end = TimeWindowTests.date(9, 17, 0)
        #expect(names(engine.step(.clock, at: start, calendar: calendar).fired) == ["WorkHours"])
        #expect(engine.nextWindowBoundary(after: start, calendar: calendar) == end)
        let ended = engine.step(.clock, at: end, calendar: calendar)
        #expect(ended.fired.isEmpty && names(ended.ended) == ["WorkHours"])
    }

    @Test("stopping a source ends active reverting rules of that source, and editing action clears activeReverting")
    func stoppedSourceAndActionEditEndRevertingRules() {
        let btHold = Rule(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000041")!, name: "HeadphonesHold",
            revertsWhenEnded: true, trigger: .bluetoothConnected(nameContains: "AirPods"),
            action: .showZone(.hidden, seconds: 10))
        var engine = RuleEngine(rules: [btHold])
        let now = TimeWindowTests.date(9, 10, 0)
        #expect(engine.step(.bluetooth(.baseline([])), at: now, calendar: calendar) == .none)
        let connected = engine.step(
            .bluetooth(.connected(id: "aa:bb", name: "AirPods Pro")), at: now, calendar: calendar)
        #expect(names(connected.fired) == ["HeadphonesHold"])

        // Stopping .bluetooth (e.g. permission revoked) ends HeadphonesHold cleanly so it can fire again on restart!
        let stopped = engine.step(.stopped(.bluetooth), at: now, calendar: calendar)
        #expect(names(stopped.ended) == ["HeadphonesHold"])
        #expect(engine.step(.bluetooth(.baseline([])), at: now, calendar: calendar) == .none)
        let reconnected = engine.step(
            .bluetooth(.connected(id: "aa:bb", name: "AirPods Pro")), at: now, calendar: calendar)
        #expect(names(reconnected.fired) == ["HeadphonesHold"])

        // Editing only rule.action removes it from activeReverting so it is not stuck on old action state.
        var edited = btHold
        edited.action = .showZone(.alwaysHidden, seconds: 10)
        engine.replaceRules([edited])
        let disconnected = engine.step(
            .bluetooth(.disconnected(id: "aa:bb", name: "AirPods Pro")), at: now, calendar: calendar)
        #expect(disconnected.ended.isEmpty)
    }
}
