import Foundation

/// Why a rule did not act when its event came (RULE-10, RULE-15, RULE-16).
public enum RuleSkip: String, CaseIterable, Sendable {
    case notApproved = "not-approved"
    case needsLocation = "needs-location"
    case needsBluetooth = "needs-bluetooth"
    case needsAccessibility = "needs-accessibility"
    /// The item it shows is known only by its position, or NookBar has no reading that names it (RULE-15).
    case identityUnstable = "identity-unstable"
    /// macOS has not asked, or the user denied, Automation of the app an AppleScript rule names (RULE-14).
    case needsAutomation = "needs-automation"
}

/// Why a rule's action failed (RULE-10).
public enum RuleFailure: String, CaseIterable, Sendable {
    /// The item is not in the last reading with every zone shown.
    case itemNotFound = "item-not-found"
    case profileNotFound = "profile-not-found"
    /// The profile's switch was refused for another reason than Accessibility or an unnamed item.
    case profileRefused = "profile-refused"
}

/// What became of a rule when its event came (RULE-10): case names and numbers only, never a name, a network, a device,
/// a bundle or a command (INV4).
public enum RuleOutcome: Equatable, Sendable {
    /// Seconds nil: until its time window ends.
    case showedZone(Zone, seconds: Int?)
    case showedItem(seconds: Int?)
    case heldZone(Zone)
    case heldItem
    case switchedProfile
    case revertedProfile
    case skipped(RuleSkip)
    case failed(RuleFailure)

    /// The outcome as the log names it.
    public var logName: String {
        switch self {
        case .showedZone(let zone, let seconds): "showed \(zone.rawValue) \(Self.length(seconds))"
        case .showedItem(let seconds): "showed an item \(Self.length(seconds))"
        case .heldZone(let zone): "held \(zone.rawValue) while true"
        case .heldItem: "held an item while true"
        case .switchedProfile: "switched profile"
        case .revertedProfile: "reverted profile"
        case .skipped(let skip): "skipped: \(skip.rawValue)"
        case .failed(let failure): "failed: \(failure.rawValue)"
        }
    }

    private static func length(_ seconds: Int?) -> String {
        seconds.map { "for \($0) s" } ?? "until its window ends"
    }
}

/// One line of the rule log (RULE-10): when, which rule by its ID, and what became of it. The pane shows the rule's
/// name as it is now, so the file holds no name (Q6 of slice 9).
public struct RuleLogEntry: Equatable, Sendable {
    public var date: Date
    public var rule: UUID
    public var outcome: RuleOutcome

    public init(date: Date, rule: UUID, outcome: RuleOutcome) {
        self.date = date
        self.rule = rule
        self.outcome = outcome
    }
}

/// The rule log as `rule-log.json` keeps it (RULE-10): newest first, at most `limit` entries, none older than
/// `longest`.
public struct RuleLog: Equatable, Sendable {
    public static let schemaVersion = 1
    public static let limit = 200
    public static let longest: TimeInterval = 30 * 24 * 60 * 60

    public private(set) var entries: [RuleLogEntry]

    public init(entries: [RuleLogEntry] = []) {
        self.entries = entries
    }

    /// Adds `entry` first, then keeps the newest `limit` entries that are not older than `longest` at `now`.
    public mutating func add(_ entry: RuleLogEntry, now: Date) {
        entries.insert(entry, at: 0)
        prune(now: now)
    }

    /// Drops what is past the limit or older than `longest` at `now`.
    public mutating func prune(now: Date) {
        entries = Array(entries.filter { now.timeIntervalSince($0.date) <= Self.longest }.prefix(Self.limit))
    }
}

extension RuleOutcome: Codable {
    private enum CodingKeys: String, CodingKey {
        case outcome, zone, seconds, reason
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .outcome) {
        case "showed-zone":
            self = .showedZone(
                try container.decode(Zone.self, forKey: .zone),
                seconds: try container.decodeIfPresent(Int.self, forKey: .seconds))
        case "showed-item":
            self = .showedItem(seconds: try container.decodeIfPresent(Int.self, forKey: .seconds))
        case "held-zone":
            self = .heldZone(try container.decode(Zone.self, forKey: .zone))
        case "held-item":
            self = .heldItem
        case "switched-profile":
            self = .switchedProfile
        case "reverted-profile":
            self = .revertedProfile
        case "skipped":
            guard let skip = RuleSkip(rawValue: try container.decode(String.self, forKey: .reason)) else {
                throw DecodingError.dataCorruptedError(forKey: .reason, in: container, debugDescription: "unknown")
            }
            self = .skipped(skip)
        case "failed":
            guard let failure = RuleFailure(rawValue: try container.decode(String.self, forKey: .reason)) else {
                throw DecodingError.dataCorruptedError(forKey: .reason, in: container, debugDescription: "unknown")
            }
            self = .failed(failure)
        case let outcome:
            throw DecodingError.dataCorruptedError(
                forKey: .outcome, in: container, debugDescription: "unknown outcome \(outcome)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .showedZone(let zone, let seconds):
            try container.encode("showed-zone", forKey: .outcome)
            try container.encode(zone, forKey: .zone)
            try container.encodeIfPresent(seconds, forKey: .seconds)
        case .showedItem(let seconds):
            try container.encode("showed-item", forKey: .outcome)
            try container.encodeIfPresent(seconds, forKey: .seconds)
        case .switchedProfile:
            try container.encode("switched-profile", forKey: .outcome)
        case .heldZone(let zone):
            try container.encode("held-zone", forKey: .outcome)
            try container.encode(zone, forKey: .zone)
        case .heldItem:
            try container.encode("held-item", forKey: .outcome)
        case .revertedProfile:
            try container.encode("reverted-profile", forKey: .outcome)
        case .skipped(let skip):
            try container.encode("skipped", forKey: .outcome)
            try container.encode(skip.rawValue, forKey: .reason)
        case .failed(let failure):
            try container.encode("failed", forKey: .outcome)
            try container.encode(failure.rawValue, forKey: .reason)
        }
    }
}

extension RuleLogEntry: Codable {
    private enum CodingKeys: String, CodingKey {
        case date, rule
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let text = try container.decode(String.self, forKey: .date)
        guard let date = try? Date(text, strategy: .iso8601) else {
            throw DecodingError.dataCorruptedError(forKey: .date, in: container, debugDescription: "not a date")
        }
        self.init(
            date: date, rule: try container.decode(UUID.self, forKey: .rule), outcome: try RuleOutcome(from: decoder))
    }

    public func encode(to encoder: any Encoder) throws {
        try outcome.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(date.formatted(.iso8601), forKey: .date)
        try container.encode(rule, forKey: .rule)
    }
}

extension RuleLog: Codable {
    private enum CodingKeys: String, CodingKey {
        case entries
    }

    /// One entry of the file, or nil when it is not one this build reads.
    private struct LossyEntry: Decodable {
        let entry: RuleLogEntry?

        init(from decoder: any Decoder) throws {
            entry = try? RuleLogEntry(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let listed = try container.decodeIfPresent([LossyEntry].self, forKey: .entries) ?? []
        self.init(entries: Array(listed.compactMap(\.entry).sorted { $0.date > $1.date }.prefix(Self.limit)))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(entries, forKey: .entries)
    }
}

/// Where an item is, by the last reading with every zone shown (RULE-15).
public enum ItemPlacement: Equatable, Sendable {
    case placed(Zone)
    /// Not in a reading that names every other item.
    case missing
    /// No such reading, or one with items known only by their position: the item may be one of them.
    case unstable

    /// The item's place in `reading`, which must place every zone (`MenuBarReading.placesEveryZone`); nil when NookBar
    /// has no such reading.
    public static func of(_ key: ItemKey, in reading: MenuBarReading?) -> ItemPlacement {
        guard let reading else { return .unstable }
        let placed = BarMembers.placed(in: reading)
        guard !placed.isEmpty else { return .unstable }
        for (index, zone) in placed where reading.identities[index].stableKey == key {
            return .placed(zone)
        }
        // An item known only by its position may be this one when it has this key's bundle, or none at all; on macOS 26
        // that includes Control Center's and SystemUIServer's items that NookBar locks as system items (R4.c of
        // SPEC-FURL-2026-11-28-001).
        let mayBeIt = zip(reading.identities, reading.items).contains { identity, item in
            switch identity {
            case .temporary(let temporary):
                temporary.bundleIdentifier == nil || temporary.bundleIdentifier == key.bundleIdentifier
            case .system:
                LockedItems.bundles.contains(key.bundleIdentifier)
                    && item.reading.bundleIdentifier == key.bundleIdentifier
            case .stable, .own:
                false
            }
        }
        return mayBeIt ? .unstable : .missing
    }
}

/// A rule's row in Settings › Rules (R1, R7 of slice 9).
public enum RuleStatus: Equatable, Sendable {
    case active
    case off
    case notApproved
    case needs(Permission)
    case noBattery
    case waitingForStableName
    case profileNotFound
    /// A trigger this build does not watch, such as one a later build adds: it never fires.
    case unsupported
    /// The app an AppleScript rule names has not been asked, or denied, Automation (RULE-14).
    case needsAutomation

    /// The status of `rule`, from what NookBar knows now.
    public static func of(
        _ rule: Rule, approved: Bool, granted: Set<Permission>, hasBattery: Bool?,
        placement: (ItemKey) -> ItemPlacement,
        profiles: Set<UUID>, automation: (String) -> AutomationState? = { _ in nil }
    ) -> RuleStatus {
        guard rule.isEnabled else { return .off }
        guard rule.trigger.source != nil else { return .unsupported }
        switch rule.trigger {
        case .shellCommand where !approved, .appleScript where !approved:
            return .notApproved
        case .batteryBelow where hasBattery == false:
            return .noBattery
        default:
            if let permission = rule.trigger.neededPermission, !granted.contains(permission) {
                return .needs(permission)
            }
        }
        switch rule.action {
        case .switchProfile(let id) where !profiles.contains(id):
            return .profileNotFound
        case .showItem(let key, _) where placement(key) == .unstable:
            return .waitingForStableName
        default:
            break
        }
        // An icon rule pictures only an item with a stable name (RULE-15; R2.d of slice 14).
        if case .iconChanged(let key, _) = rule.trigger, placement(key) == .unstable {
            return .waitingForStableName
        }
        // An AppleScript rule follows Automation's last answer for its app; none yet reads Active (R3 of
        // SPEC-FURL-2026-11-10-006).
        if case .appleScript(let check) = rule.trigger, let answer = automation(check.target),
            answer == .denied || answer == .notAsked
        {
            return .needsAutomation
        }
        return .active
    }

    /// Whether an enabled rule waits for something NookBar does not have yet, as Copy Diagnostics counts it.
    public var isWaiting: Bool {
        switch self {
        case .needs, .waitingForStableName, .needsAutomation: true
        default: false
        }
    }
}

/// The rules' line of Copy Diagnostics (R8 of slice 9): counts only.
public struct RuleDiagnostics: Equatable, Sendable {
    public var rules: Int
    public var enabled: Int
    public var notApproved: Int
    public var waiting: Int
    public var leases: Int

    public init(rules: Int, enabled: Int, notApproved: Int, waiting: Int, leases: Int) {
        self.rules = rules
        self.enabled = enabled
        self.notApproved = notApproved
        self.waiting = waiting
        self.leases = leases
    }

    public var line: String {
        "Rules: \(rules), enabled \(enabled), not approved \(notApproved), waiting \(waiting), leases \(leases)"
    }
}
