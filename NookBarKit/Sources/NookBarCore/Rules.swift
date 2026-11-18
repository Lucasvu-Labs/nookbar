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

/// One line of AppleScript for one app (RULE-14, ADR-FURL-2026-11-10-004): it counts as true when it returns a value
/// other than false or a non-zero integer, checked every `intervalSeconds` while its rule is on and `target` allows
/// Automation. It runs only with an `approval` of this exact script for this target (RULE-11).
public struct AppleScriptCheck: Equatable, Sendable {
    /// The bundle identifier of the one app the script talks to.
    public var target: String
    public var script: String
    public var intervalSeconds: Int
    public var approval: Data?

    public init(target: String, script: String, intervalSeconds: Int, approval: Data? = nil) {
        self.target = target
        self.script = script
        self.intervalSeconds = intervalSeconds
        self.approval = approval
    }
}

/// What makes a rule fire (RULE-02 to RULE-08, RULE-14, SPEC-FURL-2026-11-18-003 R1).
public enum RuleTrigger: Equatable, Sendable {
    case appLaunched(bundleIdentifier: String)
    case appQuit(bundleIdentifier: String)
    case appActivated(bundleIdentifier: String)
    case batteryBelow(percent: Int)
    case powerAdapter(connected: Bool)
    case wifiJoined(networkName: String)
    case wifiDisconnected
    case wifiNotMatching(networkName: String)
    /// Nil is any device.
    case bluetoothConnected(nameContains: String?)
    case bluetoothDisconnected(nameContains: String?)
    case displayConnected(display: DisplayKey, name: String?)
    case systemAppearance(dark: Bool)
    case timeWindow(TimeWindow)
    case shellCommand(ShellCheck)
    case iconChanged(item: ItemKey, intervalSeconds: Int)
    case appleScript(AppleScriptCheck)

    /// Whether a rule with this trigger can hold while true and revert when its condition ends (`SPEC-003` R1).
    public var supportsRevert: Bool {
        switch self {
        case .appQuit, .bluetoothDisconnected, .iconChanged: false
        case .appLaunched, .appActivated, .batteryBelow, .powerAdapter, .wifiJoined, .wifiDisconnected,
            .wifiNotMatching, .bluetoothConnected, .displayConnected, .systemAppearance, .timeWindow, .shellCommand,
            .appleScript:
            true
        }
    }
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
    public var revertsWhenEnded: Bool
    public var trigger: RuleTrigger
    public var action: RuleAction

    public init(
        id: UUID = UUID(), name: String, isEnabled: Bool = true, revertsWhenEnded: Bool = false,
        trigger: RuleTrigger, action: RuleAction
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.revertsWhenEnded = revertsWhenEnded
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
    /// How long a show lasts when a rule that is not a time window gives no length.
    public static let defaultShowSeconds = 10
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
        case .appleScript(var check):
            check.intervalSeconds = clamp(check.intervalSeconds, RuleLimits.shellIntervalSeconds)
            rule.trigger = .appleScript(check)
        case .displayConnected(let display, let rawName):
            let trimmed = rawName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let kept = trimmed.flatMap { $0.isEmpty ? nil : String($0.prefix(256)) }
            rule.trigger = .displayConnected(display: display, name: kept)
        case .appLaunched, .appQuit, .appActivated, .powerAdapter, .wifiJoined, .wifiDisconnected, .wifiNotMatching,
            .bluetoothConnected, .bluetoothDisconnected, .systemAppearance:
            break
        }
        if !rule.trigger.supportsRevert {
            rule.revertsWhenEnded = false
        }
        // No length means "until the window ends" only for a time window; any other trigger shows for 10 s (Q5 of
        // slice 9).
        let isWindow = if case .timeWindow = trigger { true } else { false }
        func length(_ seconds: Int?) -> Int? {
            guard let seconds else { return isWindow ? nil : RuleLimits.defaultShowSeconds }
            return clamp(seconds, RuleLimits.showSeconds)
        }
        switch action {
        case .showItem(let item, let seconds):
            rule.action = .showItem(item, seconds: length(seconds))
        case .showZone(let zone, let seconds):
            rule.action = .showZone(zone, seconds: length(seconds))
        case .switchProfile:
            break
        }
        return rule
    }
}

extension Rule: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, name, isEnabled, revertsWhenEnded, trigger, action
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            isEnabled: try container.decode(Bool.self, forKey: .isEnabled),
            revertsWhenEnded: try container.decodeIfPresent(Bool.self, forKey: .revertsWhenEnded) ?? false,
            trigger: try container.decode(RuleTrigger.self, forKey: .trigger),
            action: try container.decode(RuleAction.self, forKey: .action))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(isEnabled, forKey: .isEnabled)
        if revertsWhenEnded {
            try container.encode(true, forKey: .revertsWhenEnded)
        }
        try container.encode(trigger, forKey: .trigger)
        try container.encode(action, forKey: .action)
    }
}

extension RuleTrigger: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, bundleIdentifier, percent, connected, networkName, nameContains, startMinute, endMinute, weekdays
        case command, intervalSeconds, approval, item, target, script, display, name, dark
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
        case "wifiDisconnected": self = .wifiDisconnected
        case "wifiNotMatching": self = .wifiNotMatching(networkName: try string(.networkName))
        case "bluetoothConnected":
            self = .bluetoothConnected(nameContains: try container.decodeIfPresent(String.self, forKey: .nameContains))
        case "bluetoothDisconnected":
            self = .bluetoothDisconnected(
                nameContains: try container.decodeIfPresent(String.self, forKey: .nameContains))
        case "displayConnected":
            self = .displayConnected(
                display: try container.decode(DisplayKey.self, forKey: .display),
                name: try container.decodeIfPresent(String.self, forKey: .name))
        case "systemAppearance":
            self = .systemAppearance(dark: try container.decode(Bool.self, forKey: .dark))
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
        case "appleScript":
            self = .appleScript(
                AppleScriptCheck(
                    target: try string(.target), script: try string(.script),
                    intervalSeconds: try int(.intervalSeconds),
                    approval: try container.decodeIfPresent(Data.self, forKey: .approval)))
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
        case .wifiDisconnected:
            try container.encode("wifiDisconnected", forKey: .kind)
        case .wifiNotMatching(let name):
            try container.encode("wifiNotMatching", forKey: .kind)
            try container.encode(name, forKey: .networkName)
        case .bluetoothConnected(let part):
            try container.encode("bluetoothConnected", forKey: .kind)
            if let part {
                try container.encode(part, forKey: .nameContains)
            } else {
                try container.encodeNil(forKey: .nameContains)
            }
        case .bluetoothDisconnected(let part):
            try container.encode("bluetoothDisconnected", forKey: .kind)
            if let part {
                try container.encode(part, forKey: .nameContains)
            } else {
                try container.encodeNil(forKey: .nameContains)
            }
        case .displayConnected(let display, let name):
            try container.encode("displayConnected", forKey: .kind)
            try container.encode(display, forKey: .display)
            try container.encodeIfPresent(name, forKey: .name)
        case .systemAppearance(let dark):
            try container.encode("systemAppearance", forKey: .kind)
            try container.encode(dark, forKey: .dark)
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
        case .appleScript(let check):
            try container.encode("appleScript", forKey: .kind)
            try container.encode(check.target, forKey: .target)
            try container.encode(check.script, forKey: .script)
            try container.encode(check.intervalSeconds, forKey: .intervalSeconds)
            if let approval = check.approval {
                try container.encode(approval, forKey: .approval)
            } else {
                try container.encodeNil(forKey: .approval)
            }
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

/// The rules a document holds, as `rules.json` keeps them (RULE-17, D4): at most `RuleLimits.rules`, clamped, one per
/// ID. The rules it could not load, because their trigger or action is unknown or incomplete, their ID came before, or
/// they came past the limit, are kept as they were written and written back after the others, so a later build's rules
/// survive a save (R1 of slice 9).
public struct RuleSet: Equatable, Sendable {
    public static let schemaVersion = 1

    public var rules: [Rule]
    public var keptAsWritten: [JSONValue]

    public init(rules: [Rule] = [], keptAsWritten: [JSONValue] = []) {
        self.rules = rules
        self.keptAsWritten = keptAsWritten
    }

    /// How many rules of the document did not load.
    public var notLoaded: Int {
        keptAsWritten.count
    }
}

extension RuleSet: Codable {
    private enum CodingKeys: String, CodingKey {
        case rules
    }

    /// One element of the document's list: the rule this NookBar reads from it, if any, and the element as written.
    private struct LossyRule: Decodable {
        let rule: Rule?
        let written: JSONValue?

        init(from decoder: any Decoder) throws {
            rule = try? Rule(from: decoder)
            written = try? JSONValue(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let listed = try container.decodeIfPresent([LossyRule].self, forKey: .rules) ?? []
        var rules: [Rule] = []
        var kept: [JSONValue] = []
        var ids: Set<UUID> = []
        for element in listed {
            // A second rule with an ID already loaded is not loaded: an approval is kept per rule (review F1 of
            // slice 9).
            if let rule = element.rule, rules.count < RuleLimits.rules, ids.insert(rule.id).inserted {
                rules.append(rule.clamped())
            } else if let written = element.written {
                kept.append(written)
            }
        }
        self.init(rules: rules, keptAsWritten: kept)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        var list = container.nestedUnkeyedContainer(forKey: .rules)
        for rule in rules {
            try list.encode(rule)
        }
        for written in keptAsWritten {
            try list.encode(written)
        }
    }
}
