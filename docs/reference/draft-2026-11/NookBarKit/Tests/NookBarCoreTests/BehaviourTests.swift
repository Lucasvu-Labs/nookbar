import CoreGraphics
import Foundation
import NookBarCore
import Testing

@Suite("FuzzySearch")
struct FuzzySearchTests {
    @Test("matches characters in order, ignoring case and accents")
    func matching() {
        #expect(FuzzySearch.score("dich", in: "Dịch") != nil)
        #expect(FuzzySearch.score("wifi", in: "Wi‑Fi") != nil)
        #expect(FuzzySearch.score("bt", in: "Bluetooth") != nil)
        #expect(FuzzySearch.score("xyz", in: "Bluetooth") == nil)
        #expect(FuzzySearch.score("", in: "Anything") == 0)
    }

    @Test("prefixes and word starts rank first; ties keep their order")
    func ranking() {
        let names = ["Battery", "Bluetooth", "Notes Bar", "Dropbox"]
        #expect(FuzzySearch.rank(names, query: "b", name: { $0 }).prefix(2) == ["Battery", "Bluetooth"])
        #expect(FuzzySearch.rank(names, query: "bar", name: { $0 }).first == "Notes Bar")
        #expect(FuzzySearch.rank(names, query: "  ", name: { $0 }) == names)
    }
}

@Suite("Motion")
struct MotionTests {
    @Test("the spring starts at 0, overshoots a little and settles at 1")
    func spring() {
        let spring = SpringCurve()
        #expect(spring.progress(at: 0) == 0)
        #expect(abs(spring.dampingRatio - 0.78) < 0.01)
        let samples = stride(from: 0.0, through: 0.6, by: 0.01).map(spring.progress)
        #expect(samples.max()! > 1)
        #expect(samples.max()! < 1.05)
        #expect(abs(spring.progress(at: 1) - 1) < 0.001)
    }

    @Test("a drag path has 20 eased steps and ends exactly at the target")
    func trajectory() {
        let points = DragTrajectory.points(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 10))
        #expect(points.count == 20)
        #expect(points.last == CGPoint(x: 100, y: 10))
        #expect(points[0].x < 2)
        #expect(abs(points[9].x - 50) < 1)
        #expect(SyntheticEvent.tag == 0x4655_524C)
    }
}

@Suite("VisualHash")
struct VisualHashTests {
    @Test("needs 64 grey values and sets a bit for each one at or above the mean")
    func hashing() {
        #expect(VisualHash(luminance: [UInt8](repeating: 0, count: 10)) == nil)
        let half = [UInt8](repeating: 0, count: 32) + [UInt8](repeating: 255, count: 32)
        #expect(VisualHash(luminance: half)?.bits == 0xFFFF_FFFF_0000_0000)
    }

    @Test("more than 12 differing bits is a change")
    func change() {
        let base = VisualHash(bits: 0)
        #expect(!VisualHash(bits: 0xFFF).hasChanged(from: base))
        #expect(VisualHash(bits: 0x1FFF).hasChanged(from: base))
        #expect(VisualHash(bits: 0x1FFF).distance(to: base) == 13)
    }
}

@Suite("Rules")
struct RulesTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    func date(_ weekday: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        // 2026-10-18 is a Sunday (weekday 1).
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 17 + weekday, hour: hour, minute: minute))!
    }

    @Test("a time window holds between its ends; one past midnight belongs to the day it started")
    func windows() {
        let office = TimeWindow(start: 9 * 60, end: 17 * 60, weekdays: [2, 3, 4, 5, 6])
        #expect(office.contains(date(2, 10), calendar: calendar))
        #expect(!office.contains(date(1, 10), calendar: calendar))
        #expect(!office.contains(date(2, 17), calendar: calendar))
        let night = TimeWindow(start: 22 * 60, end: 6 * 60, weekdays: [6])
        #expect(night.contains(date(6, 23), calendar: calendar))
        #expect(night.contains(date(7, 2), calendar: calendar))
        #expect(!night.contains(date(2, 2), calendar: calendar))
        #expect(office.nextBoundary(after: date(2, 8), calendar: calendar) == date(2, 9))
    }

    @Test("rules fire when their condition becomes true, not again while it holds")
    func edges() {
        let low = Rule(name: "Low", condition: .batteryBelow(percent: 20), action: .showZone(.hidden, seconds: 10))
        let unplugged = Rule(
            name: "Unplugged", condition: .powerAdapter(connected: false), action: .showZone(.hidden, seconds: 10))
        let home = Rule(name: "Home", condition: .wifiNetwork(ssid: "Home"), action: .showZone(.hidden, seconds: 10))
        let off = Rule(
            name: "Off", isEnabled: false, condition: .appLaunched(bundleIdentifier: "a"),
            action: .showZone(.hidden, seconds: 1))
        let zoom = Rule(
            name: "Zoom", condition: .appLaunched(bundleIdentifier: "us.zoom.xos"),
            action: .showZone(.hidden, seconds: 1))
        var evaluator = RuleEvaluator(rules: [low, unplugged, home, off, zoom], calendar: calendar)

        let fired1 = evaluator.receive(.power(batteryPercent: 50, onAdapter: true)).map(\.name)
        #expect(fired1.isEmpty)
        let fired2 = evaluator.receive(.power(batteryPercent: 15, onAdapter: false)).map(\.name)
        #expect(fired2 == ["Low", "Unplugged"])
        let fired3 = evaluator.receive(.power(batteryPercent: 10, onAdapter: false)).map(\.name)
        #expect(fired3.isEmpty)
        let fired4 = evaluator.receive(.wifi(ssid: "Home")).map(\.name)
        #expect(fired4 == ["Home"])
        let fired5 = evaluator.receive(.wifi(ssid: "Home")).map(\.name)
        #expect(fired5.isEmpty)
        let fired6 = evaluator.receive(.wifi(ssid: nil)).map(\.name)
        #expect(fired6.isEmpty)
        let fired7 = evaluator.receive(.wifi(ssid: "Home")).map(\.name)
        #expect(fired7 == ["Home"])
        let fired8 = evaluator.receive(.appLaunched("a")).map(\.name)
        #expect(fired8.isEmpty)
        let fired9 = evaluator.receive(.appLaunched("us.zoom.xos")).map(\.name)
        #expect(fired9 == ["Zoom"])
    }

    @Test("script and time-window rules fire on the change to true, and windows report the time left")
    func scriptsAndClock() {
        let script = Rule(
            name: "S", condition: .script(ScriptCheck(command: "true", interval: 5)),
            action: .showZone(.hidden, seconds: 1))
        let window = Rule(
            name: "W", condition: .timeWindow(TimeWindow(start: 9 * 60, end: 10 * 60)),
            action: .showZone(.hidden, seconds: 0))
        var evaluator = RuleEvaluator(rules: [script, window], calendar: calendar)
        #expect(ScriptCheck(command: "x", interval: 5).interval == 60)
        let fired10 = evaluator.receive(.scriptFinished(ruleID: script.id, succeeded: true)).map(\.name)
        #expect(fired10 == ["S"])
        let fired11 = evaluator.receive(.scriptFinished(ruleID: script.id, succeeded: true)).map(\.name)
        #expect(fired11.isEmpty)
        let fired12 = evaluator.receive(.scriptFinished(ruleID: script.id, succeeded: false)).map(\.name)
        #expect(fired12.isEmpty)
        let fired13 = evaluator.receive(.scriptFinished(ruleID: script.id, succeeded: true)).map(\.name)
        #expect(fired13 == ["S"])
        let fired14 = evaluator.receive(.clock(date(2, 8))).map(\.name)
        #expect(fired14.isEmpty)
        let fired15 = evaluator.receive(.clock(date(2, 9, 30))).map(\.name)
        #expect(fired15 == ["W"])
        let fired16 = evaluator.receive(.clock(date(2, 9, 45))).map(\.name)
        #expect(fired16.isEmpty)
        #expect(evaluator.secondsLeft(in: window, at: date(2, 9, 30)) == TimeInterval(30 * 60))
        #expect(evaluator.nextClockEvent(after: date(2, 9, 30)) == date(2, 10))
    }

    @Test("leases merge: an item or zone goes back only when its last lease ends")
    func leases() {
        var leases = RevealLeases()
        let now = Date(timeIntervalSinceReferenceDate: 0)
        let first = leases.reveal(itemID: "a", until: now.addingTimeInterval(10))
        let again = leases.reveal(itemID: "a", until: now.addingTimeInterval(5))
        #expect(first)
        #expect(!again)
        leases.show(zone: .hidden, until: now.addingTimeInterval(3))
        #expect(leases.nextExpiry == now.addingTimeInterval(3))
        let zoneEnded = leases.expire(at: now.addingTimeInterval(4))
        #expect(zoneEnded.items.isEmpty && zoneEnded.zones == [.hidden])
        let second = leases.expire(at: now.addingTimeInterval(10))
        #expect(second.items == ["a"])
        #expect(leases.nextExpiry == nil)
    }

    @Test("only a command that reads on screen as it runs can be approved")
    func approvableCommands() {
        #expect(ScriptCheck.canApprove("pgrep -x zoom.us"))
        #expect(ScriptCheck.canApprove("pgrep -x 'Trình duyệt'"))
        #expect(ScriptCheck.canApprove(String(repeating: "a", count: ScriptCheck.longestApprovable)))
        #expect(!ScriptCheck.canApprove(""))
        #expect(!ScriptCheck.canApprove(String(repeating: "a", count: ScriptCheck.longestApprovable + 1)))
        // Newline, tab, NUL, line separator, right-to-left override, isolates, zero-width space, private use.
        for hidden in ["\n", "\t", "\u{0}", "\u{2028}", "\u{202E}", "\u{2066}", "\u{2069}", "\u{200B}", "\u{E000}"] {
            #expect(!ScriptCheck.canApprove("echo safe" + hidden + "tail"), "\(hidden.unicodeScalars.first!.value)")
        }
    }
}

@Suite("Profiles")
struct ProfilesTests {
    @Test("Clean Setup hides everything that can move; Focus Mode moves only items outside the allowed list")
    func templates() {
        let items = [item("clock", x: 900, fixed: true), item("a", x: 100), item("b", x: 200)]
        let clean = Profiles.cleanSetup(from: items, name: "Clean")
        #expect(clean.arrangement == Arrangement(visible: ["clock"], alwaysHidden: ["a", "b"]))
        let focused = Profiles.focusArrangement(
            from: Arrangement(visible: ["a", "b", "clock"], hidden: ["c"]), allowed: ["b"], fixed: ["clock"])
        #expect(focused == Arrangement(visible: ["b", "clock"], hidden: ["c", "a"]))
    }

    @Test("import takes a valid export, gives clashing profiles new IDs and refuses bad files")
    func importExport() throws {
        let existing = [Profile(name: "Work")]
        let data = try Profiles.exportJSON(existing + [Profile(name: "  Play  ")])
        let imported = try Profiles.importJSON(data, existing: existing)
        #expect(imported.map(\.name) == ["Work", "Play"])
        #expect(imported[0].id != existing[0].id)
        #expect(throws: ProfileError.unreadable) { try Profiles.importJSON(Data("{}".utf8), existing: []) }
        #expect(throws: ProfileError.empty) { try Profiles.importJSON(Data("[]".utf8), existing: []) }
        #expect(throws: ProfileError.tooLarge) {
            try Profiles.importJSON(Data(count: Profiles.maximumImportSize + 1), existing: [])
        }
        let unnamed = try Profiles.exportJSON([Profile(name: "   ")])
        #expect(throws: ProfileError.invalidName) { try Profiles.importJSON(unnamed, existing: []) }
    }

    @Test("spacers snap to the offered widths; a group's badge counts its items that are present")
    func spacersAndGroups() {
        #expect(MenuBarSpacer(width: 13).width == 16)
        #expect(MenuBarSpacer(width: 100).width == 32)
        #expect(ItemGroup(name: "G", itemIDs: ["a", "b", "c"]).badgeCount(present: ["a", "c", "z"]) == 2)
    }
}

@Suite("Appearance")
struct AppearanceTests {
    @Test("contrast runs from 1 to 21 and colors stay in range")
    func contrast() {
        #expect(abs(RGBAColor.black.contrast(with: .white) - 21) < 0.01)
        #expect(RGBAColor.white.contrast(with: .white) == 1)
        #expect(RGBAColor(red: 2, green: -1, blue: 0.5, alpha: 3) == RGBAColor(red: 1, green: 0, blue: 0.5, alpha: 1))
    }

    @Test("a fill too close to the icons' color is flagged; faint fills and no fill are not")
    func poorContrast() {
        let nearBlack = MenuBarStyle(fill: .solid(RGBAColor(red: 0.1, green: 0.1, blue: 0.1)))
        #expect(nearBlack.hasPoorContrast(menuBarIsDark: false))
        #expect(!nearBlack.hasPoorContrast(menuBarIsDark: true))
        #expect(
            !MenuBarStyle(fill: .solid(RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.2))).hasPoorContrast(
                menuBarIsDark: false))
        #expect(!MenuBarStyle().isActive)
        #expect(MenuBarStyle(shadow: true).isActive)
        #expect(MenuBarStyle(cornerRadius: 50).cornerRadius == 20)
    }

    @Test("per-display styles apply only when turned on")
    func perDisplay() {
        let special = MenuBarStyle(shadow: true)
        var settings = StyleSettings(perDisplay: ["2": special])
        #expect(settings.style(forDisplay: "2") == MenuBarStyle())
        settings.usesPerDisplay = true
        #expect(settings.style(forDisplay: "2") == special)
        #expect(settings.style(forDisplay: "3") == MenuBarStyle())
    }
}

@Suite("Settings and commands")
struct SettingsAndCommandTests {
    @Test("settings from an older or edited file keep what they can and fall back for the rest")
    func tolerantDecoding() throws {
        let json = #"{"showsOnHover": true, "autoCollapseDelay": 500, "newItemZone": "sideways", "hotKeys": 7}"#
        let settings = try JSONDecoder().decode(FurlSettings.self, from: Data(json.utf8))
        #expect(settings.showsOnHover)
        #expect(settings.autoCollapseDelay == 60)
        #expect(settings.newItemZone == .hidden)
        #expect(settings.hotKeys == FurlSettings().hotKeys)
        let roundTrip = try JSONDecoder().decode(FurlSettings.self, from: JSONEncoder().encode(settings))
        #expect(roundTrip == settings)
    }

    @Test("values read from a file go through the same limits as values from the editor")
    func clampedDecoding() throws {
        func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
            try JSONDecoder().decode(type, from: Data(json.utf8))
        }
        #expect(try decode(ScriptCheck.self, #"{"command": "true", "interval": 0}"#).interval == 60)
        let window = try decode(TimeWindow.self, #"{"start": -5, "end": 5000, "weekdays": [0, 2, 9]}"#)
        #expect(window == TimeWindow(start: 0, end: 1439, weekdays: [2]))
        let style = try decode(MenuBarStyle.self, #"{"cornerRadius": 50, "borderWidth": -1}"#)
        #expect(style.cornerRadius == 20)
        #expect(style.borderWidth == 0)
        #expect(style.fill == .none)
        let spacer = try decode(MenuBarSpacer.self, #"{"id": "\#(UUID().uuidString)", "width": 13}"#)
        #expect(spacer.width == 16)
        #expect(
            try decode(RGBAColor.self, #"{"red": 3, "green": -1, "blue": 0.5}"#)
                == RGBAColor(red: 1, green: 0, blue: 0.5))
    }

    @Test("shortcuts need ⌘, ⌥ or ⌃ and show in macOS order")
    func hotKeys() {
        #expect(HotKey.quickSearchDefault.displayText == "⇧⌘Space")
        #expect(HotKey(keyCode: 0, modifiers: [.control, .option], keyLabel: "A").displayText == "⌃⌥A")
        #expect(!HotKey(keyCode: 0, modifiers: [.shift], keyLabel: "A").isUsable)
        #expect(HotKey.quickSearchDefault.isUsable)
    }

    @Test("furl:// links read zones, times, profiles and sections; anything else is refused")
    func commands() throws {
        func command(_ text: String) -> FurlCommand? { FurlCommand(url: URL(string: text)!) }
        #expect(command("furl://toggle") == .toggle(.hidden))
        #expect(command("FURL://toggle?zone=always-hidden") == .toggle(.alwaysHidden))
        #expect(command("furl://show?seconds=99999") == .show(.hidden, seconds: 3_600))
        #expect(command("furl://show?zone=hidden") == .show(.hidden, seconds: nil))
        #expect(command("furl://show?seconds=nan") == .show(.hidden, seconds: nil))
        #expect(command("furl://show?seconds=inf") == .show(.hidden, seconds: nil))
        #expect(command("furl://profile?name=Work") == .profile(.name("Work")))
        let id = UUID()
        #expect(command("furl://profile?id=\(id.uuidString)") == .profile(.id(id)))
        #expect(command("furl://settings?section=rules") == .settings(section: "rules"))
        #expect(command("furl://search") == .quickSearch)
        #expect(command("furl://quick-search") == .quickSearch)
        #expect(command("furl://bar") == .secondaryBar)
        #expect(command("furl://secondary-bar") == .secondaryBar)
        #expect(command("furl://focus") == .focusMode)
        #expect(command("furl://focus-mode") == .focusMode)
        #expect(command("nookbar://toggle") == .toggle(.hidden))
        #expect(command("nookbar://quick-search") == .quickSearch)
        #expect(command("nookbar://focus-mode") == .focusMode)
        for refused in ["https://toggle", "furl://delete", "furl://toggle?zone=visible", "furl://profile"] {
            #expect(command(refused) == nil)
        }
    }

    @Test("items get stable IDs; the clock and Control Center itself are fixed")
    func identities() {
        #expect(MenuBarItem.makeID(bundleIdentifier: "com.a", name: " Sync ", position: 2) == "com.a/Sync")
        #expect(MenuBarItem.makeID(bundleIdentifier: "com.a", name: nil, position: 2) == "com.a/#2")
        #expect(
            FixedItems.isFixed(
                bundleIdentifier: "com.apple.controlcenter", axIdentifier: "com.apple.menuextra.clock", title: "x"))
        #expect(
            !FixedItems.isFixed(
                bundleIdentifier: "com.apple.controlcenter", axIdentifier: "com.apple.menuextra.wifi", title: "Wi‑Fi"))
        #expect(
            FixedItems.isFixed(bundleIdentifier: "com.apple.controlcenter", axIdentifier: nil, title: "Control Center"))
        #expect(ControlItem.master.autosaveName == "FurlMaster")
        #expect(ControlItem.hiddenDivider.accessibilityIdentifier == "com.lucasvu-labs.nookbar.hiddenDivider")
        #expect(MenuBarScan(controls: [.master: .zero]).knowsZones == false)
        #expect(MenuBarScan(controls: [.hiddenDivider: .zero, .alwaysHiddenDivider: .zero]).knowsZones)
    }
}
