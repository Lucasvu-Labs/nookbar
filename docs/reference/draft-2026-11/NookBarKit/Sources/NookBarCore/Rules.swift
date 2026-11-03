import Foundation

/// A daily time range, such as working hours, optionally only on some weekdays. A range whose end is before its
/// start runs past midnight.
public struct TimeWindow: Codable, Equatable, Hashable, Sendable {
    /// Minutes after midnight.
    public var start: Int
    public var end: Int
    /// Calendar weekdays (1 is Sunday); empty means every day.
    public var weekdays: Set<Int>

    public init(start: Int, end: Int, weekdays: Set<Int> = []) {
        self.start = min(max(start, 0), 1439)
        self.end = min(max(end, 0), 1439)
        self.weekdays = weekdays.filter { (1...7).contains($0) }
    }

    /// Values from a file go through the same limits as values from the editor.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            start: try values.decode(Int.self, forKey: .start), end: try values.decode(Int.self, forKey: .end),
            weekdays: try values.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? [])
    }

    public func contains(_ date: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute, .weekday], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let weekday = parts.weekday ?? 1
        if start <= end {
            return (weekdays.isEmpty || weekdays.contains(weekday)) && minute >= start && minute < end
        }
        // Past midnight: the late part belongs to today's weekday, the early part to yesterday's.
        if minute >= start { return weekdays.isEmpty || weekdays.contains(weekday) }
        if minute < end {
            let yesterday = weekday == 1 ? 7 : weekday - 1
            return weekdays.isEmpty || weekdays.contains(yesterday)
        }
        return false
    }

    /// The next moment after `date` when the window starts or ends, so one timer can wait for it.
    public func nextBoundary(after date: Date, calendar: Calendar) -> Date? {
        let candidates = [start, end].compactMap { minutes in
            calendar.nextDate(
                after: date, matching: DateComponents(hour: minutes / 60, minute: minutes % 60, second: 0),
                matchingPolicy: .nextTime)
        }
        return candidates.min()
    }
}

/// A shell command that counts as true when it exits with 0, checked every `interval` seconds while its rule is on.
/// It runs only with an `approval` that holds for this exact command (ADR-FURL-2026-10-22-005).
public struct ScriptCheck: Codable, Equatable, Hashable, Sendable {
    public var command: String
    public var interval: TimeInterval
    /// Furl's signature over `command`, made when the user saved or approved it in Settings; `nil` until then.
    public var approval: String?

    public init(command: String, interval: TimeInterval, approval: String? = nil) {
        self.command = command
        self.interval = interval.isFinite ? min(max(60, interval), 86_400) : 60
        self.approval = approval
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            command: try values.decode(String.self, forKey: .command),
            interval: try values.decode(TimeInterval.self, forKey: .interval),
            approval: try? values.decodeIfPresent(String.self, forKey: .approval))
    }

    /// The longest command Furl approves; a longer one is hard to read in full first.
    public static let longestApprovable = 2_000

    /// Whether `command` can be read in full before it is approved: not empty, not too long, and free of control,
    /// invisible-format and separator characters (newlines, bidirectional overrides, zero-width spaces) that could
    /// hide or disguise part of it.
    public static func canApprove(_ command: String) -> Bool {
        guard !command.isEmpty, command.count <= longestApprovable else { return false }
        return command.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned:
                false
            default:
                true
            }
        }
    }
}

/// What makes a rule fire. Rules fire on the change, not again while the condition keeps holding.
public enum RuleCondition: Codable, Equatable, Hashable, Sendable {
    case appLaunched(bundleIdentifier: String)
    case appQuit(bundleIdentifier: String)
    case appActivated(bundleIdentifier: String)
    case batteryBelow(percent: Int)
    case powerAdapter(connected: Bool)
    case wifiNetwork(ssid: String)
    case bluetoothConnected(nameContains: String)
    case timeWindow(TimeWindow)
    case script(ScriptCheck)
    case iconChanged(itemID: String)
}

/// What a rule does.
public enum RuleAction: Codable, Equatable, Hashable, Sendable {
    /// Moves the item into view for a while (a reveal lease), then back.
    case revealItem(itemID: String, seconds: TimeInterval)
    /// Opens a zone for a while.
    case showZone(MenuBarZone, seconds: TimeInterval)
    case switchProfile(id: UUID)
}

public struct Rule: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var condition: RuleCondition
    public var action: RuleAction

    public init(id: UUID = UUID(), name: String, isEnabled: Bool = true, condition: RuleCondition, action: RuleAction) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.condition = condition
        self.action = action
    }
}

/// Something that happened and may fire rules. The platform layer reports these; nothing is polled except the
/// script checks and icon comparisons the user turned on.
public enum RuleEvent: Equatable, Sendable {
    case appLaunched(String)
    case appQuit(String)
    case appActivated(String)
    case power(batteryPercent: Int?, onAdapter: Bool)
    case wifi(ssid: String?)
    case bluetoothConnected(name: String)
    case clock(Date)
    case scriptFinished(ruleID: UUID, succeeded: Bool)
    case iconChanged(itemID: String)
}

/// Decides which rules fire for each event. It remembers the last power, network and script results so that a
/// condition fires once when it becomes true.
public struct RuleEvaluator: Sendable {
    public private(set) var rules: [Rule]
    private var batteryPercent: Int?
    private var onAdapter: Bool?
    private var ssid: String?
    private var insideWindows: Set<UUID> = []
    private var scriptResults: [UUID: Bool] = [:]
    private let calendar: Calendar

    public init(rules: [Rule], calendar: Calendar = .current) {
        self.rules = rules
        self.calendar = calendar
    }

    public mutating func replaceRules(_ rules: [Rule]) {
        self.rules = rules
        let ids = Set(rules.map(\.id))
        insideWindows = insideWindows.filter(ids.contains)
        scriptResults = scriptResults.filter { ids.contains($0.key) }
    }

    /// The rules this event fires, in rule order.
    public mutating func receive(_ event: RuleEvent) -> [Rule] {
        let enabled = rules.filter(\.isEnabled)
        var fired: [Rule] = []
        switch event {
        case .appLaunched(let id):
            fired = enabled.filter { $0.condition == .appLaunched(bundleIdentifier: id) }
        case .appQuit(let id):
            fired = enabled.filter { $0.condition == .appQuit(bundleIdentifier: id) }
        case .appActivated(let id):
            fired = enabled.filter { $0.condition == .appActivated(bundleIdentifier: id) }
        case .power(let percent, let adapter):
            let previousPercent = batteryPercent
            let previousAdapter = onAdapter
            batteryPercent = percent
            onAdapter = adapter
            fired = enabled.filter { rule in
                switch rule.condition {
                case .batteryBelow(let threshold):
                    guard let percent else { return false }
                    return percent < threshold && (previousPercent.map { $0 >= threshold } ?? true)
                case .powerAdapter(let connected):
                    return adapter == connected && previousAdapter != connected
                default:
                    return false
                }
            }
        case .wifi(let network):
            let previous = ssid
            ssid = network
            fired = enabled.filter { rule in
                guard case .wifiNetwork(let wanted) = rule.condition else { return false }
                return network == wanted && previous != wanted
            }
        case .bluetoothConnected(let name):
            fired = enabled.filter { rule in
                guard case .bluetoothConnected(let part) = rule.condition else { return false }
                return part.isEmpty || name.localizedCaseInsensitiveContains(part)
            }
        case .clock(let date):
            for rule in enabled {
                guard case .timeWindow(let window) = rule.condition else { continue }
                if window.contains(date, calendar: calendar) {
                    if insideWindows.insert(rule.id).inserted { fired.append(rule) }
                } else {
                    insideWindows.remove(rule.id)
                }
            }
        case .scriptFinished(let ruleID, let succeeded):
            let previous = scriptResults[ruleID]
            scriptResults[ruleID] = succeeded
            if succeeded, previous != true, let rule = enabled.first(where: { $0.id == ruleID }) { fired = [rule] }
        case .iconChanged(let itemID):
            fired = enabled.filter { $0.condition == .iconChanged(itemID: itemID) }
        }
        return fired
    }

    /// The next start or end of any enabled time window, for scheduling the next `.clock` event.
    public func nextClockEvent(after date: Date) -> Date? {
        rules.filter(\.isEnabled).compactMap { rule -> Date? in
            guard case .timeWindow(let window) = rule.condition else { return nil }
            return window.nextBoundary(after: date, calendar: calendar)
        }.min()
    }

    /// How long a fired time-window rule should keep its item or zone shown: until the window ends.
    public func secondsLeft(in rule: Rule, at date: Date) -> TimeInterval? {
        guard case .timeWindow(let window) = rule.condition,
            let end = calendar.nextDate(
                after: date, matching: DateComponents(hour: window.end / 60, minute: window.end % 60, second: 0),
                matchingPolicy: .nextTime)
        else { return nil }
        return end.timeIntervalSince(date)
    }
}

/// Requests to keep items or zones shown until a time. Overlapping requests merge: an item goes back only when
/// its last request ends (RULE-09).
public struct RevealLeases: Equatable, Sendable {
    public private(set) var items: [String: Date] = [:]
    public private(set) var zones: [MenuBarZone: Date] = [:]

    public init() {}

    /// Returns whether the item was not revealed before.
    @discardableResult
    public mutating func reveal(itemID: String, until date: Date) -> Bool {
        let isNew = items[itemID] == nil
        items[itemID] = max(items[itemID] ?? date, date)
        return isNew
    }

    @discardableResult
    public mutating func show(zone: MenuBarZone, until date: Date) -> Bool {
        let isNew = zones[zone] == nil
        zones[zone] = max(zones[zone] ?? date, date)
        return isNew
    }

    /// Ends every lease due at `date`; returns the items and zones whose last lease ended.
    public mutating func expire(at date: Date) -> (items: [String], zones: [MenuBarZone]) {
        let endedItems = items.filter { $0.value <= date }.map(\.key).sorted()
        let endedZones = MenuBarZone.allCases.filter { zones[$0].map { $0 <= date } ?? false }
        for id in endedItems { items[id] = nil }
        for zone in endedZones { zones[zone] = nil }
        return (endedItems, endedZones)
    }

    public mutating func cancel(itemID: String) {
        items[itemID] = nil
    }

    public var nextExpiry: Date? {
        (Array(items.values) + Array(zones.values)).min()
    }

    public func isRevealed(_ itemID: String) -> Bool {
        items[itemID] != nil
    }
}

/// One line of the rule log in Settings (RULE-10).
public struct RuleLogEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public let date: Date
    public let ruleName: String
    public let detail: String

    public init(id: UUID = UUID(), date: Date, ruleName: String, detail: String) {
        self.id = id
        self.date = date
        self.ruleName = ruleName
        self.detail = detail
    }
}
