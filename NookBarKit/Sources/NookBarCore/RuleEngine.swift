import Foundation

extension TimeWindow {
    /// One time the window holds: the calendar day it starts on, its start and its end. A window whose end comes
    /// before its start runs past midnight and belongs to the day it starts on (RULE-06).
    public struct Occurrence: Equatable, Sendable {
        /// The year, month and day it starts on, in the calendar it was found with: one window holds once a day, so a
        /// change of time zone or clock finds the same day again and the rule does not fire twice (R9.e).
        public var day: DateComponents
        public var start: Date
        public var end: Date

        public init(day: DateComponents, start: Date, end: Date) {
            self.day = day
            self.start = start
            self.end = end
        }
    }

    /// Whether the window has a length: a start equal to its end holds never.
    public var isEmpty: Bool {
        startMinute == endMinute
    }

    /// The occurrence that holds `date`, if any: today's, or yesterday's when it runs past midnight.
    public func occurrence(holding date: Date, calendar: Calendar) -> Occurrence? {
        guard !isEmpty else { return nil }
        let today = calendar.startOfDay(for: date)
        for offset in [0, -1] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                let occurrence = occurrence(startingOn: day, calendar: calendar)
            else { continue }
            if occurrence.start <= date, date < occurrence.end {
                return occurrence
            }
        }
        return nil
    }

    /// The first start after `date`, on a weekday the window allows; nil for an empty window.
    public func nextStart(after date: Date, calendar: Calendar) -> Date? {
        guard !isEmpty else { return nil }
        let today = calendar.startOfDay(for: date)
        for offset in 0...8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                let occurrence = occurrence(startingOn: day, calendar: calendar)
            else { continue }
            if occurrence.start > date {
                return occurrence.start
            }
        }
        return nil
    }

    /// The occurrence that starts on `day` (any time of it), or nil when the window skips that weekday.
    func occurrence(startingOn day: Date, calendar: Calendar) -> Occurrence? {
        let weekday = calendar.component(.weekday, from: day)
        guard weekdays.isEmpty || weekdays.contains(weekday) else { return nil }
        guard let start = Self.time(startMinute, on: day, calendar: calendar) else { return nil }
        let endDay = endMinute > startMinute ? day : calendar.date(byAdding: .day, value: 1, to: day)
        guard let endDay, let end = Self.time(endMinute, on: endDay, calendar: calendar), end > start else {
            return nil
        }
        return Occurrence(day: calendar.dateComponents([.year, .month, .day], from: day), start: start, end: end)
    }

    /// `minute` after midnight on `day`, by the clock: a time that a change to summer time skips is the next one that
    /// exists, and one it repeats is the first.
    private static func time(_ minute: Int, on day: Date, calendar: Calendar) -> Date? {
        calendar.date(
            bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day, matchingPolicy: .nextTime,
            repeatedTimePolicy: .first, direction: .forward)
    }
}

/// The internal battery and the power adapter, as macOS reports them (RULE-03).
public struct PowerReading: Equatable, Sendable {
    /// The internal battery's charge in percent; nil on a Mac without one.
    public var batteryPercent: Int?
    public var onAdapter: Bool

    public init(batteryPercent: Int?, onAdapter: Bool) {
        self.batteryPercent = batteryPercent
        self.onAdapter = onAdapter
    }
}

/// An app's change that app rules watch (RULE-02), by bundle identifier.
public enum AppEvent: Equatable, Sendable {
    case launched(String)
    case quit(String)
    /// The app in front changed to this one; nil when it has no bundle identifier.
    case activated(String?)
}

/// What a Bluetooth source reports (RULE-05): the devices connected when it started, then each connection and
/// disconnection, by the device's address, with its name as macOS gives it.
public enum BluetoothEvent: Equatable, Sendable {
    case baseline(Set<String>)
    case connected(id: String, name: String)
    case disconnected(id: String)
}

/// Where a rule's events come from (RULE-01): each source runs only while an enabled rule needs it.
public enum RuleSource: String, CaseIterable, Sendable {
    case apps
    case power
    case wifi
    case bluetooth
    case clock
    case shell
    /// The icon checks of RULE-08 (slice 14): one loop per enabled rule, while Check Icon Changes is on.
    case icon
    /// The AppleScript checks of RULE-14: one loop per approved enabled rule.
    case appleScript = "applescript"
}

/// What the rule engine takes in (RULE-02 to RULE-07).
public enum RuleEvent: Equatable, Sendable {
    /// The app in front when the app source started: a baseline, which fires nothing.
    case appsBaseline(frontmost: String?)
    case app(AppEvent)
    /// A reading of the power source; the first after the source starts is a baseline.
    case power(PowerReading)
    /// The Wi-Fi network's name, nil while none is joined; the first after the source starts is a baseline. The source
    /// runs only while Location is granted, so a nil name never means "no access" (RULE-04).
    case wifi(String?)
    case bluetooth(BluetoothEvent)
    /// Time passed, the Mac woke, or the clock, the time zone or the day changed: windows are read again.
    case clock
    /// A rule's approved command was checked: true when it exited with 0 (RULE-07).
    case shellChecked(rule: UUID, succeeded: Bool)
    /// An AppleScript rule's check ended (RULE-14): true only when the script ran and its wrapper exited with 0.
    case appleScriptChecked(rule: UUID, succeeded: Bool)
    /// A rule's item showed another picture than the one before (RULE-08, R2 of slice 14).
    case iconChanged(rule: UUID)
    /// A source stopped: its next reading is a baseline again.
    case stopped(RuleSource)
}

/// The rules' pure logic (RULE-02 to RULE-07, D1 of slice 9): it takes events with the time they came and returns the
/// enabled rules they fire, once per change. It keeps what each source last reported, so a source that starts reports
/// a baseline first and fires nothing for what was already so.
public struct RuleEngine: Sendable {
    /// A Wi-Fi name that comes back this soon after it was lost is the same network, as when the Mac roams between
    /// access points (R3.a, Q4).
    public static let roamingGrace: TimeInterval = 10

    public private(set) var rules: [Rule]
    private var frontmost: String??
    private var power: PowerReading?
    private var network: String??
    private var lostNetwork: (name: String, at: Date)?
    private var devices: Set<String>?
    private var succeeded: [UUID: Bool] = [:]
    private var firedWindows: [UUID: DateComponents] = [:]

    public init(rules: [Rule] = []) {
        self.rules = rules
    }

    /// Takes the rules as they are now. What a rule that is gone or changed its trigger remembered goes with it.
    public mutating func replaceRules(_ rules: [Rule]) {
        let kept = Dictionary(rules.map { ($0.id, $0.trigger) }, uniquingKeysWith: { first, _ in first })
        let old = Dictionary(self.rules.map { ($0.id, $0.trigger) }, uniquingKeysWith: { first, _ in first })
        for id in Set(succeeded.keys).union(firedWindows.keys) where kept[id] == nil || kept[id] != old[id] {
            succeeded[id] = nil
            firedWindows[id] = nil
        }
        self.rules = rules
    }

    /// The enabled rules that `event` fires at `date`, in the order the rules are listed.
    public mutating func receive(_ event: RuleEvent, at date: Date, calendar: Calendar) -> [Rule] {
        switch event {
        case .appsBaseline(let app):
            frontmost = .some(app)
            return []
        case .app(let change):
            return receive(change)
        case .power(let reading):
            defer { power = reading }
            guard let before = power else { return [] }
            return fired { trigger in
                switch trigger {
                case .batteryBelow(let percent):
                    guard let old = before.batteryPercent, let new = reading.batteryPercent else { return false }
                    return old >= percent && new < percent
                case .powerAdapter(let connected):
                    return before.onAdapter != reading.onAdapter && reading.onAdapter == connected
                default:
                    return false
                }
            }
        case .wifi(let name):
            return receive(network: name, at: date)
        case .bluetooth(let change):
            return receive(change)
        case .clock:
            var result: [Rule] = []
            for rule in rules where rule.isEnabled {
                guard case .timeWindow(let window) = rule.trigger,
                    let occurrence = window.occurrence(holding: date, calendar: calendar),
                    firedWindows[rule.id] != occurrence.day
                else { continue }
                firedWindows[rule.id] = occurrence.day
                result.append(rule)
            }
            return result
        case .shellChecked(let id, let ok):
            let before = succeeded[id]
            succeeded[id] = ok
            guard ok, before != true else { return [] }
            return rules.filter { $0.id == id && $0.isEnabled && Self.isShell($0.trigger) }
        case .appleScriptChecked(let id, let ok):
            let before = succeeded[id]
            succeeded[id] = ok
            guard ok, before != true else { return [] }
            return rules.filter { rule in
                guard rule.id == id, rule.isEnabled, case .appleScript = rule.trigger else { return false }
                return true
            }
        case .iconChanged(let id):
            return rules.filter { rule in
                guard rule.id == id, rule.isEnabled, case .iconChanged = rule.trigger else { return false }
                return true
            }
        case .stopped(let source):
            switch source {
            case .apps: frontmost = nil
            case .power: power = nil
            case .wifi:
                network = nil
                lostNetwork = nil
            case .bluetooth: devices = nil
            case .clock, .shell, .icon, .appleScript: break
            }
            return []
        }
    }

    /// The next time a window starts, for the one-shot timer that reads the windows again (R9).
    public func nextWindowStart(after date: Date, calendar: Calendar) -> Date? {
        rules.compactMap { rule -> Date? in
            guard rule.isEnabled, case .timeWindow(let window) = rule.trigger else { return nil }
            return window.nextStart(after: date, calendar: calendar)
        }.min()
    }

    private mutating func receive(_ change: AppEvent) -> [Rule] {
        switch change {
        case .launched(let bundle):
            return fired { $0 == .appLaunched(bundleIdentifier: bundle) }
        case .quit(let bundle):
            return fired { $0 == .appQuit(bundleIdentifier: bundle) }
        case .activated(let bundle):
            // The same app in front again, as after a click inside it, is no change (R2.a).
            guard frontmost != .some(bundle) else { return [] }
            frontmost = .some(bundle)
            guard let bundle else { return [] }
            return fired { $0 == .appActivated(bundleIdentifier: bundle) }
        }
    }

    private mutating func receive(network name: String?, at date: Date) -> [Rule] {
        guard let before = network else {
            network = .some(name)
            return []
        }
        network = .some(name)
        guard let name else {
            if let before {
                lostNetwork = (before, date)
            }
            return []
        }
        if before == name {
            return []
        }
        if before == nil, let lost = lostNetwork, lost.name == name, date.timeIntervalSince(lost.at) < Self.roamingGrace
        {
            lostNetwork = nil
            return []
        }
        lostNetwork = nil
        return fired { $0 == .wifiJoined(networkName: name) }
    }

    private mutating func receive(_ change: BluetoothEvent) -> [Rule] {
        switch change {
        case .baseline(let connected):
            devices = connected
            return []
        case .disconnected(let id):
            devices?.remove(id)
            return []
        case .connected(let id, let name):
            guard var known = devices else {
                // Without a baseline a connection is part of what was already so.
                devices = [id]
                return []
            }
            guard known.insert(id).inserted else { return [] }
            devices = known
            return fired { trigger in
                guard case .bluetoothConnected(let part) = trigger else { return false }
                guard let part else { return true }
                return name.range(of: part, options: .caseInsensitive) != nil
            }
        }
    }

    private func fired(_ matches: (RuleTrigger) -> Bool) -> [Rule] {
        rules.filter { $0.isEnabled && matches($0.trigger) }
    }

    private static func isShell(_ trigger: RuleTrigger) -> Bool {
        if case .shellCommand = trigger {
            return true
        }
        return false
    }
}

extension RuleTrigger {
    /// The source whose events fire this trigger; nil for one this build does not watch (RULE-08 comes with slice 14).
    public var source: RuleSource? {
        switch self {
        case .appLaunched, .appQuit, .appActivated: .apps
        case .batteryBelow, .powerAdapter: .power
        case .wifiJoined: .wifi
        case .bluetoothConnected: .bluetooth
        case .timeWindow: .clock
        case .shellCommand: .shell
        case .iconChanged: .icon
        case .appleScript: .appleScript
        }
    }

    /// The permission the trigger's source needs (RULE-04, RULE-05, PERM-05).
    public var neededPermission: Permission? {
        switch self {
        case .wifiJoined: .location
        case .bluetoothConnected: .bluetooth
        case .iconChanged: .screenRecording
        default: nil
        }
    }

    /// Whether the trigger runs text the user approves: a shell command or an AppleScript (RULE-11, RULE-14).
    public var needsApproval: Bool {
        approvedText != nil
    }

    /// The trigger's kind as the log names it: never its bundle, network, device or command.
    public var logName: String {
        switch self {
        case .appLaunched: "app-launched"
        case .appQuit: "app-quit"
        case .appActivated: "app-activated"
        case .batteryBelow: "battery"
        case .powerAdapter: "power-adapter"
        case .wifiJoined: "wifi"
        case .bluetoothConnected: "bluetooth"
        case .timeWindow: "time-window"
        case .shellCommand: "shell"
        case .iconChanged: "icon"
        case .appleScript: "applescript"
        }
    }
}

extension RuleSet {
    /// The sources the enabled rules need (RULE-01): a disabled rule starts nothing.
    public var neededSources: Set<RuleSource> {
        Set(rules.filter(\.isEnabled).compactMap(\.trigger.source))
    }

    /// The permissions a rule needs while it exists, enabled or not (PERM-05).
    public var neededPermissions: Set<Permission> {
        Set(rules.compactMap(\.trigger.neededPermission))
    }
}
