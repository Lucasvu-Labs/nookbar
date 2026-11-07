import Foundation

/// A daily time range on some weekdays (RULE-06). A range whose end comes before its start runs past midnight.
public struct TimeWindow: Equatable, Sendable {
    /// Minutes after midnight, 0 to 1439.
    public var startMinute: Int
    public var endMinute: Int
    /// Calendar weekdays, 1 (Sunday) to 7; empty means every day.
    public var weekdays: Set<Int>

    public init(startMinute: Int, endMinute: Int, weekdays: Set<Int> = []) {
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.weekdays = weekdays
    }
}

/// A shell command that counts as true when it exits with 0, checked every `intervalSeconds` while its rule is on
/// (RULE-07). It runs only with an `approval` for this exact command (RULE-11, ADR-FURL-2026-10-22-005).
public struct ShellCheck: Equatable, Sendable {
    public var command: String
    public var intervalSeconds: Int
    public var approval: Data?

    public init(command: String, intervalSeconds: Int, approval: Data? = nil) {
        self.command = command
        self.intervalSeconds = intervalSeconds
        self.approval = approval
    }
}

/// What makes a rule fire (RULE-02 to RULE-08).
public enum RuleTrigger: Equatable, Sendable {
    case appLaunched(bundleIdentifier: String)
    case appQuit(bundleIdentifier: String)
    case appActivated(bundleIdentifier: String)
    case batteryBelow(percent: Int)
    case powerAdapter(connected: Bool)
    case wifiJoined(networkName: String)
    /// Nil is any device.
    case bluetoothConnected(nameContains: String?)
    case timeWindow(TimeWindow)
    case shellCommand(ShellCheck)
    case iconChanged(item: ItemKey, intervalSeconds: Int)
}

/// What a rule does when it fires.
public enum RuleAction: Equatable, Sendable {
    /// Shows an item for `seconds`, or until its time window ends when nil (RULE-09).
    case showItem(ItemKey, seconds: Int?)
    case showZone(Zone, seconds: Int?)
    case switchProfile(UUID)
}

public struct Rule: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var trigger: RuleTrigger
    public var action: RuleAction

    public init(id: UUID = UUID(), name: String, isEnabled: Bool = true, trigger: RuleTrigger, action: RuleAction) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.trigger = trigger
        self.action = action
    }
}

/// The rule editor's limits, which every value read from a file goes through too (RULE-17).
public enum RuleLimits {
    public static let rules = 200
    public static let nameLength = 64
    public static let batteryPercent = 5...95
    public static let shellIntervalSeconds = 60...86_400
    public static let iconIntervalSeconds = 10...600
    public static let showSeconds = 1...3600
    public static let minuteOfDay = 0...1439
}

extension Rule {
    /// This rule with every value inside `RuleLimits`.
    public func clamped() -> Rule {
        func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
            min(max(value, range.lowerBound), range.upperBound)
        }
        var rule = self
        rule.name = String(name.prefix(RuleLimits.nameLength))
        switch trigger {
        case .batteryBelow(let percent):
            rule.trigger = .batteryBelow(percent: clamp(percent, RuleLimits.batteryPercent))
        case .timeWindow(let window):
            rule.trigger = .timeWindow(
                TimeWindow(
                    startMinute: clamp(window.startMinute, RuleLimits.minuteOfDay),
                    endMinute: clamp(window.endMinute, RuleLimits.minuteOfDay),
                    weekdays: window.weekdays.filter { (1...7).contains($0) }))
        case .shellCommand(var check):
            check.intervalSeconds = clamp(check.intervalSeconds, RuleLimits.shellIntervalSeconds)
            rule.trigger = .shellCommand(check)
        case .iconChanged(let item, let interval):
            rule.trigger = .iconChanged(item: item, intervalSeconds: clamp(interval, RuleLimits.iconIntervalSeconds))
        case .appLaunched, .appQuit, .appActivated, .powerAdapter, .wifiJoined, .bluetoothConnected:
            break
        }
        switch action {
        case .showItem(let item, let seconds):
            rule.action = .showItem(item, seconds: seconds.map { clamp($0, RuleLimits.showSeconds) })
        case .showZone(let zone, let seconds):
            rule.action = .showZone(zone, seconds: seconds.map { clamp($0, RuleLimits.showSeconds) })
        case .switchProfile:
            break
        }
        return rule
    }
}

extension Rule: Codable {}

extension RuleTrigger: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, bundleIdentifier, percent, connected, networkName, nameContains, startMinute, endMinute, weekdays
        case command, intervalSeconds, approval, item
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys) throws -> String { try container.decode(String.self, forKey: key) }
        func int(_ key: CodingKeys) throws -> Int { try container.decode(Int.self, forKey: key) }
        switch try string(.kind) {
        case "appLaunched": self = .appLaunched(bundleIdentifier: try string(.bundleIdentifier))
        case "appQuit": self = .appQuit(bundleIdentifier: try string(.bundleIdentifier))
        case "appActivated": self = .appActivated(bundleIdentifier: try string(.bundleIdentifier))
        case "batteryBelow": self = .batteryBelow(percent: try int(.percent))
        case "powerAdapter": self = .powerAdapter(connected: try container.decode(Bool.self, forKey: .connected))
        case "wifiJoined": self = .wifiJoined(networkName: try string(.networkName))
        case "bluetoothConnected":
            self = .bluetoothConnected(nameContains: try container.decodeIfPresent(String.self, forKey: .nameContains))
        case "timeWindow":
            self = .timeWindow(
                TimeWindow(
                    startMinute: try int(.startMinute), endMinute: try int(.endMinute),
                    weekdays: try container.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? []))
        case "shellCommand":
            self = .shellCommand(
                ShellCheck(
                    command: try string(.command), intervalSeconds: try int(.intervalSeconds),
                    approval: try container.decodeIfPresent(Data.self, forKey: .approval)))
        case "iconChanged":
            self = .iconChanged(
                item: try container.decode(ItemKey.self, forKey: .item), intervalSeconds: try int(.intervalSeconds))
        case let kind:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container, debugDescription: "unknown trigger \(kind)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .appLaunched(let bundle):
            try container.encode("appLaunched", forKey: .kind)
            try container.encode(bundle, forKey: .bundleIdentifier)
        case .appQuit(let bundle):
            try container.encode("appQuit", forKey: .kind)
            try container.encode(bundle, forKey: .bundleIdentifier)
        case .appActivated(let bundle):
            try container.encode("appActivated", forKey: .kind)
            try container.encode(bundle, forKey: .bundleIdentifier)
        case .batteryBelow(let percent):
            try container.encode("batteryBelow", forKey: .kind)
            try container.encode(percent, forKey: .percent)
        case .powerAdapter(let connected):
            try container.encode("powerAdapter", forKey: .kind)
            try container.encode(connected, forKey: .connected)
        case .wifiJoined(let name):
            try container.encode("wifiJoined", forKey: .kind)
            try container.encode(name, forKey: .networkName)
        case .bluetoothConnected(let part):
            try container.encode("bluetoothConnected", forKey: .kind)
            if let part {
                try container.encode(part, forKey: .nameContains)
            } else {
                try container.encodeNil(forKey: .nameContains)
            }
        case .timeWindow(let window):
            try container.encode("timeWindow", forKey: .kind)
            try container.encode(window.startMinute, forKey: .startMinute)
            try container.encode(window.endMinute, forKey: .endMinute)
            try container.encode(window.weekdays.sorted(), forKey: .weekdays)
        case .shellCommand(let check):
            try container.encode("shellCommand", forKey: .kind)
            try container.encode(check.command, forKey: .command)
            try container.encode(check.intervalSeconds, forKey: .intervalSeconds)
            if let approval = check.approval {
                try container.encode(approval, forKey: .approval)
            } else {
                try container.encodeNil(forKey: .approval)
            }
        case .iconChanged(let item, let interval):
            try container.encode("iconChanged", forKey: .kind)
            try container.encode(item, forKey: .item)
            try container.encode(interval, forKey: .intervalSeconds)
        }
    }
}

extension RuleAction: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, item, zone, seconds, profile
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let seconds = try container.decodeIfPresent(Int.self, forKey: .seconds)
        switch try container.decode(String.self, forKey: .kind) {
        case "showItem": self = .showItem(try container.decode(ItemKey.self, forKey: .item), seconds: seconds)
        case "showZone": self = .showZone(try container.decode(Zone.self, forKey: .zone), seconds: seconds)
        case "switchProfile": self = .switchProfile(try container.decode(UUID.self, forKey: .profile))
        case let kind:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container, debugDescription: "unknown action \(kind)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .showItem(let item, let seconds):
            try container.encode("showItem", forKey: .kind)
            try container.encode(item, forKey: .item)
            try container.encode(seconds, forKey: .seconds)
        case .showZone(let zone, let seconds):
            try container.encode("showZone", forKey: .kind)
            try container.encode(zone, forKey: .zone)
            try container.encode(seconds, forKey: .seconds)
        case .switchProfile(let profile):
            try container.encode("switchProfile", forKey: .kind)
            try container.encode(profile, forKey: .profile)
        }
    }
}

/// The rules a document holds, as `rules.json` will (RULE-17, D4): at most `RuleLimits.rules`, clamped, with a count of
/// the rules that did not load because their trigger or action is unknown or incomplete, or they came past the limit.
public struct RuleSet: Equatable, Sendable {
    public var rules: [Rule]
    public var notLoaded: Int

    public init(rules: [Rule] = [], notLoaded: Int = 0) {
        self.rules = rules
        self.notLoaded = notLoaded
    }
}

extension RuleSet: Codable {
    private enum CodingKeys: String, CodingKey {
        case rules
    }

    /// One element of the document's list, or nil when it is not a rule this NookBar reads.
    private struct LossyRule: Decodable {
        let rule: Rule?

        init(from decoder: any Decoder) throws {
            rule = try? Rule(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let listed = try container.decodeIfPresent([LossyRule].self, forKey: .rules) ?? []
        let readable = listed.compactMap { $0.rule?.clamped() }
        rules = Array(readable.prefix(RuleLimits.rules))
        notLoaded = listed.count - rules.count
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rules, forKey: .rules)
    }
}
