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
    case disconnected(id: String, name: String? = nil)
}

/// Where a rule's events come from (RULE-01): each source runs only while an enabled rule needs it.
public enum RuleSource: String, CaseIterable, Sendable {
    case apps
    case power
    case wifi
    case bluetooth
    case displays
    case appearance
    case clock
    case shell
    /// The icon checks of RULE-08 (slice 14): one loop per enabled rule, while Check Icon Changes is on.
    case icon
    /// The AppleScript checks of RULE-14: one loop per approved enabled rule.
    case appleScript = "applescript"
}

/// What the rule engine takes in (RULE-02 to RULE-07, SPEC-FURL-2026-11-18-003 R1).
public enum RuleEvent: Equatable, Sendable {
    /// The app in front when the app source started: a baseline, which fires nothing.
    case appsBaseline(frontmost: String?)
    case app(AppEvent)
    /// A reading of the power source; the first after the source starts is a baseline.
    case power(PowerReading)
    /// The Wi-Fi network's name, nil while none is joined; the first after the source starts is a baseline. The source
    /// runs only while Location is granted, so a nil name never means "no access" (RULE-04).
    case wifi(String?)
    /// The `roamingGrace` deadline after losing Wi-Fi elapsed without rejoining (`SPEC-003` R1).
    case wifiGraceElapsed
    case bluetooth(BluetoothEvent)
    /// Connected displays (`SPEC-003` R1); the first reading after starting is a baseline.
    case displays(Set<DisplayKey>)
    /// System dark/light appearance (`SPEC-003` R1); the first reading after starting is a baseline.
    case appearance(dark: Bool)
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

/// The rules' pure logic (RULE-02 to RULE-07, D1 of slice 9, SPEC-FURL-2026-11-18-003 R1): it takes events with the
/// time they came and returns both newly fired rules and `revertsWhenEnded` rules whose condition ceased to hold.
public struct RuleEngine: Sendable {
    public struct Transition: Equatable, Sendable {
        public static let none = Transition()
        public var fired: [Rule]
        public var ended: [Rule]

        public init(fired: [Rule] = [], ended: [Rule] = []) {
            self.fired = fired
            self.ended = ended
        }
    }

    /// A Wi-Fi name that comes back this soon after it was lost is the same network, as when the Mac roams between
    /// access points (R3.a, Q4).
    public static let roamingGrace: TimeInterval = 10

    public private(set) var rules: [Rule]
    private var frontmost: String??
    private var power: PowerReading?
    private var effectiveNetwork: String??
    private var pendingLoss: (from: String, deadline: Date)?
    private var devices: Set<String>?
    private var deviceNames: [String: String] = [:]
    private var bluetoothMatchedBy: [UUID: Set<String>] = [:]
    private var displays: Set<DisplayKey>?
    private var darkAppearance: Bool?
    private var succeeded: [UUID: Bool] = [:]
    private var firedWindows: [UUID: DateComponents] = [:]
    private var activeReverting: Set<UUID> = []

    public init(rules: [Rule] = []) {
        self.rules = rules
    }

    /// Next deadline at which a Wi-Fi loss passes `roamingGrace`, for a one-shot timer (`SPEC-003` R1).
    public var nextWifiDeadline: Date? {
        pendingLoss?.deadline
    }

    /// Takes the rules as they are now, returning any active `revertsWhenEnded` rules that were removed, disabled,
    /// switched off `revertsWhenEnded`, or changed their trigger (`SPEC-003` R2.c).
    @discardableResult
    public mutating func replaceRules(_ rules: [Rule]) -> [Rule] {
        let kept = Dictionary(rules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let old = Dictionary(self.rules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in Set(succeeded.keys).union(firedWindows.keys)
        where kept[id] == nil || kept[id]?.trigger != old[id]?.trigger {
            succeeded[id] = nil
            firedWindows[id] = nil
        }
        var ended: [Rule] = []
        for previous in self.rules where activeReverting.contains(previous.id) {
            guard let updated = kept[previous.id], updated.isEnabled, updated.revertsWhenEnded,
                updated.trigger == previous.trigger, updated.action == previous.action
            else {
                activeReverting.remove(previous.id)
                bluetoothMatchedBy[previous.id] = nil
                ended.append(previous)
                continue
            }
        }
        self.rules = rules
        return ended
    }

    /// The enabled rules that `event` fires at `date`, in the order the rules are listed.
    public mutating func receive(_ event: RuleEvent, at date: Date, calendar: Calendar) -> [Rule] {
        step(event, at: date, calendar: calendar).fired
    }

    /// Advances the engine on `event` at `date`, returning both newly fired rules and active `revertsWhenEnded` rules
    /// whose condition ended (`SPEC-003` R1).
    public mutating func step(_ event: RuleEvent, at date: Date, calendar: Calendar) -> Transition {
        switch event {
        case .appsBaseline(let app):
            frontmost = .some(app)
            return .none
        case .app(let change):
            return stepApp(change)
        case .power(let reading):
            return stepPower(reading)
        case .wifi(let name):
            return stepWiFi(network: name, at: date)
        case .wifiGraceElapsed:
            guard let pending = pendingLoss, date >= pending.deadline else { return .none }
            pendingLoss = nil
            return applySettledWiFi(nil)
        case .bluetooth(let change):
            return stepBluetooth(change)
        case .displays(let current):
            guard let before = displays else {
                displays = current
                return .none
            }
            displays = current
            let firedRules = recordFired { trigger in
                guard case .displayConnected(let key, _) = trigger else { return false }
                return !before.contains(key) && current.contains(key)
            }
            let endedRules = collectEnded { trigger in
                guard case .displayConnected(let key, _) = trigger else { return false }
                return !current.contains(key)
            }
            return Transition(fired: firedRules, ended: endedRules)
        case .appearance(let dark):
            guard let before = darkAppearance else {
                darkAppearance = dark
                return .none
            }
            guard before != dark else { return .none }
            darkAppearance = dark
            let firedRules = recordFired { $0 == .systemAppearance(dark: dark) }
            let endedRules = collectEnded { $0 == .systemAppearance(dark: !dark) }
            return Transition(fired: firedRules, ended: endedRules)
        case .clock:
            var firedRules: [Rule] = []
            var endedRules: [Rule] = []
            for rule in rules where rule.isEnabled {
                guard case .timeWindow(let window) = rule.trigger else { continue }
                if let occurrence = window.occurrence(holding: date, calendar: calendar) {
                    if firedWindows[rule.id] != occurrence.day {
                        firedWindows[rule.id] = occurrence.day
                        if rule.revertsWhenEnded {
                            activeReverting.insert(rule.id)
                        }
                        firedRules.append(rule)
                    }
                } else if activeReverting.remove(rule.id) != nil {
                    endedRules.append(rule)
                }
            }
            return Transition(fired: firedRules, ended: endedRules)
        case .shellChecked(let id, let ok):
            let before = succeeded[id]
            succeeded[id] = ok
            if ok, before != true {
                let matched = rules.filter { $0.id == id && $0.isEnabled && Self.isShell($0.trigger) }
                for rule in matched where rule.revertsWhenEnded {
                    activeReverting.insert(rule.id)
                }
                return Transition(fired: matched)
            }
            if !ok, activeReverting.remove(id) != nil {
                return Transition(ended: rules.filter { $0.id == id })
            }
            return .none
        case .appleScriptChecked(let id, let ok):
            let before = succeeded[id]
            succeeded[id] = ok
            if ok, before != true {
                let matched = rules.filter { rule in
                    guard rule.id == id, rule.isEnabled, case .appleScript = rule.trigger else { return false }
                    return true
                }
                for rule in matched where rule.revertsWhenEnded {
                    activeReverting.insert(rule.id)
                }
                return Transition(fired: matched)
            }
            if !ok, activeReverting.remove(id) != nil {
                return Transition(ended: rules.filter { $0.id == id })
            }
            return .none
        case .iconChanged(let id):
            return Transition(
                fired: rules.filter { rule in
                    guard rule.id == id, rule.isEnabled, case .iconChanged = rule.trigger else { return false }
                    return true
                })
        case .stopped(let source):
            let ended = collectEnded { $0.source == source }
            switch source {
            case .apps: frontmost = nil
            case .power: power = nil
            case .wifi:
                effectiveNetwork = nil
                pendingLoss = nil
            case .bluetooth:
                devices = nil
                deviceNames = [:]
                bluetoothMatchedBy = [:]
            case .displays: displays = nil
            case .appearance: darkAppearance = nil
            case .clock:
                firedWindows = [:]
            case .shell, .appleScript:
                for rule in rules where rule.trigger.source == source {
                    succeeded[rule.id] = nil
                }
            case .icon: break
            }
            return Transition(ended: ended)
        }
    }

    /// The next time a window starts, for the one-shot timer that reads the windows again (R9).
    public func nextWindowStart(after date: Date, calendar: Calendar) -> Date? {
        rules.compactMap { rule -> Date? in
            guard rule.isEnabled, case .timeWindow(let window) = rule.trigger else { return nil }
            return window.nextStart(after: date, calendar: calendar)
        }.min()
    }

    /// Next start or active reverting end boundary of any enabled time window (`SPEC-003` R1).
    public func nextWindowBoundary(after date: Date, calendar: Calendar) -> Date? {
        var dates: [Date] = []
        for rule in rules where rule.isEnabled {
            guard case .timeWindow(let window) = rule.trigger else { continue }
            if let start = window.nextStart(after: date, calendar: calendar) {
                dates.append(start)
            }
            if rule.revertsWhenEnded, let occurrence = window.occurrence(holding: date, calendar: calendar),
                occurrence.end > date
            {
                dates.append(occurrence.end)
            }
        }
        return dates.min()
    }

    private mutating func stepApp(_ change: AppEvent) -> Transition {
        switch change {
        case .launched(let bundle):
            return Transition(fired: recordFired { $0 == .appLaunched(bundleIdentifier: bundle) })
        case .quit(let bundle):
            if frontmost == .some(bundle) {
                frontmost = .some(nil)
            }
            let firedRules = recordFired { $0 == .appQuit(bundleIdentifier: bundle) }
            let endedRules = collectEnded {
                $0 == .appLaunched(bundleIdentifier: bundle) || $0 == .appActivated(bundleIdentifier: bundle)
            }
            return Transition(fired: firedRules, ended: endedRules)
        case .activated(let bundle):
            guard frontmost != .some(bundle) else { return .none }
            frontmost = .some(bundle)
            let endedRules = collectEnded { trigger in
                guard case .appActivated(let target) = trigger else { return false }
                return target != bundle
            }
            let firedRules: [Rule] =
                if let bundle {
                    recordFired { $0 == .appActivated(bundleIdentifier: bundle) }
                } else {
                    []
                }
            return Transition(fired: firedRules, ended: endedRules)
        }
    }

    private mutating func stepPower(_ reading: PowerReading) -> Transition {
        defer { power = reading }
        guard let before = power else { return .none }
        let firedRules = recordFired { trigger in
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
        let endedRules = collectEnded { trigger in
            switch trigger {
            case .batteryBelow(let percent):
                guard let new = reading.batteryPercent else { return false }
                return new >= percent
            case .powerAdapter(let connected):
                return reading.onAdapter != connected
            default:
                return false
            }
        }
        return Transition(fired: firedRules, ended: endedRules)
    }

    private mutating func stepWiFi(network name: String?, at date: Date) -> Transition {
        guard let before = effectiveNetwork else {
            effectiveNetwork = .some(name)
            return .none
        }
        if let pending = pendingLoss {
            if let name {
                if name == pending.from, date < pending.deadline {
                    pendingLoss = nil
                    return .none
                }
                pendingLoss = nil
                if date >= pending.deadline {
                    let first = applySettledWiFi(nil)
                    let second = applySettledWiFi(name)
                    return Self.merge(first, second)
                }
                return applySettledWiFi(name)
            }
            if date >= pending.deadline {
                pendingLoss = nil
                return applySettledWiFi(nil)
            }
            return .none
        }
        guard let name else {
            if let before {
                pendingLoss = (from: before, deadline: date.addingTimeInterval(Self.roamingGrace))
            }
            return .none
        }
        return applySettledWiFi(name)
    }

    private mutating func applySettledWiFi(_ next: String?) -> Transition {
        guard let before = effectiveNetwork, before != next else { return .none }
        effectiveNetwork = .some(next)
        let firedRules = recordFired { trigger in
            switch trigger {
            case .wifiJoined(let target):
                return next == target
            case .wifiDisconnected:
                return before != nil && next == nil
            case .wifiNotMatching(let target):
                let wasAway = before != target
                let isAway = next != target
                return !wasAway && isAway
            default:
                return false
            }
        }
        let endedRules = collectEnded { trigger in
            switch trigger {
            case .wifiJoined(let target):
                return next != target
            case .wifiDisconnected:
                return next != nil
            case .wifiNotMatching(let target):
                return next == target
            default:
                return false
            }
        }
        return Transition(fired: firedRules, ended: endedRules)
    }

    private static func merge(_ first: Transition, _ second: Transition) -> Transition {
        let secondEndedIDs = Set(second.ended.map(\.id))
        let secondFiredIDs = Set(second.fired.map(\.id))
        let netFired =
            first.fired.filter { !secondEndedIDs.contains($0.id) }
            + second.fired.filter { idRule in !first.fired.contains(where: { $0.id == idRule.id }) }
        let netEnded =
            first.ended.filter { !secondFiredIDs.contains($0.id) }
            + second.ended.filter { idRule in !first.ended.contains(where: { $0.id == idRule.id }) }
        return Transition(fired: netFired, ended: netEnded)
    }

    private mutating func stepBluetooth(_ change: BluetoothEvent) -> Transition {
        switch change {
        case .baseline(let connected):
            devices = connected
            return .none
        case .disconnected(let id, let providedName):
            let knownName = providedName ?? deviceNames[id]
            deviceNames[id] = nil
            let wasConnected = devices?.remove(id) != nil
            guard devices != nil, wasConnected || providedName != nil else { return .none }
            let firedRules = recordFired { trigger in
                guard case .bluetoothDisconnected(let part) = trigger else { return false }
                guard let part else { return true }
                guard let knownName else { return false }
                return knownName.range(of: part, options: .caseInsensitive) != nil
            }
            var endedRules: [Rule] = []
            for rule in rules where activeReverting.contains(rule.id) {
                guard case .bluetoothConnected = rule.trigger else { continue }
                bluetoothMatchedBy[rule.id]?.remove(id)
                if bluetoothMatchedBy[rule.id]?.isEmpty != false {
                    bluetoothMatchedBy[rule.id] = nil
                    activeReverting.remove(rule.id)
                    endedRules.append(rule)
                }
            }
            return Transition(fired: firedRules, ended: endedRules)
        case .connected(let id, let name):
            deviceNames[id] = name
            guard var known = devices else {
                // Without a baseline a connection is part of what was already so.
                devices = [id]
                return .none
            }
            guard known.insert(id).inserted else { return .none }
            devices = known
            var firedRules: [Rule] = []
            for rule in rules where rule.isEnabled {
                guard case .bluetoothConnected(let part) = rule.trigger else { continue }
                let matches = part.map { name.range(of: $0, options: .caseInsensitive) != nil } ?? true
                guard matches else { continue }
                if rule.revertsWhenEnded {
                    bluetoothMatchedBy[rule.id, default: []].insert(id)
                    if activeReverting.insert(rule.id).inserted {
                        firedRules.append(rule)
                    }
                } else {
                    firedRules.append(rule)
                }
            }
            return Transition(fired: firedRules)
        }
    }

    private mutating func recordFired(_ matches: (RuleTrigger) -> Bool) -> [Rule] {
        var result: [Rule] = []
        for rule in rules where rule.isEnabled && matches(rule.trigger) {
            if rule.revertsWhenEnded {
                activeReverting.insert(rule.id)
            }
            result.append(rule)
        }
        return result
    }

    private mutating func collectEnded(_ matches: (RuleTrigger) -> Bool) -> [Rule] {
        var result: [Rule] = []
        for rule in rules where activeReverting.contains(rule.id) && matches(rule.trigger) {
            activeReverting.remove(rule.id)
            result.append(rule)
        }
        return result
    }

    private static func isShell(_ trigger: RuleTrigger) -> Bool {
        if case .shellCommand = trigger {
            return true
        }
        return false
    }
}

extension RuleTrigger {
    /// The source whose events fire this trigger; nil for one this build does not watch.
    public var source: RuleSource? {
        switch self {
        case .appLaunched, .appQuit, .appActivated: .apps
        case .batteryBelow, .powerAdapter: .power
        case .wifiJoined, .wifiDisconnected, .wifiNotMatching: .wifi
        case .bluetoothConnected, .bluetoothDisconnected: .bluetooth
        case .displayConnected: .displays
        case .systemAppearance: .appearance
        case .timeWindow: .clock
        case .shellCommand: .shell
        case .iconChanged: .icon
        case .appleScript: .appleScript
        }
    }

    /// The permission the trigger's source needs (RULE-04, RULE-05, PERM-05).
    public var neededPermission: Permission? {
        switch self {
        case .wifiJoined, .wifiDisconnected, .wifiNotMatching: .location
        case .bluetoothConnected, .bluetoothDisconnected: .bluetooth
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
        case .wifiDisconnected: "wifi-disconnected"
        case .wifiNotMatching: "wifi-not-matching"
        case .bluetoothConnected: "bluetooth"
        case .bluetoothDisconnected: "bluetooth-disconnected"
        case .displayConnected: "display-connected"
        case .systemAppearance: "system-appearance"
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
