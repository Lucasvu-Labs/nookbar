/// A permission NookBar may ask macOS for (PERM-01, PERM-02). Each joins with the first feature that needs it
/// (ADR-FURL-2026-11-16-001): Location and Bluetooth with the Wi-Fi and Bluetooth rules (slice 9).
public enum Permission: String, CaseIterable, Sendable {
    case accessibility
    case screenRecording = "screen-recording"
    case location
    case bluetooth

    /// The permissions the welcome window offers (ONB-01): the rules' two join only where a rule needs them.
    public static let welcome: [Permission] = [.accessibility, .screenRecording]

    /// Whether only a rule needs the permission, so that it reads Not needed while no rule does (PERM-05).
    public var isForRules: Bool {
        self == .location || self == .bluetooth
    }
}

/// macOS's answer for a permission, from a check that never prompts (PERM-02). Accessibility and Screen Recording
/// answer only `granted` or `notGranted`; Location and Bluetooth also say whether the user was asked and whether a
/// configuration profile restricts them.
public enum PermissionAuthorization: Equatable, Sendable {
    case granted
    case notGranted
    case notDetermined
    case denied
    case restricted
}

/// macOS's answer for sending Apple events to one app (PERM-07, RULE-14, ADR-FURL-2026-11-10-004), from the Apple Event
/// Manager's permission check in `SystemPermissions.swift`. macOS answers only for an app that is running, and tells not
/// asked from denied without a prompt, so NookBar keeps no record of it in `settings.json`.
public enum AutomationState: Equatable, Sendable {
    case granted
    /// The user refused macOS's prompt, or turned it off in System Settings.
    case denied
    /// macOS has not asked the user yet: Allow… asks.
    case notAsked
    /// The app is not running, and macOS answers only for a running app.
    case notRunning
    /// Any other answer, with macOS's status code.
    case unknown(Int32)

    /// The Apple Event Manager's errAEEventNotPermitted, errAEEventWouldRequireUserConsent and procNotFound.
    public static let deniedStatus: Int32 = -1743
    public static let notAskedStatus: Int32 = -1744
    public static let notRunningStatus: Int32 = -600

    /// The state for the status code macOS's Automation check returned.
    public static func of(status: Int32) -> AutomationState {
        switch status {
        case 0: .granted
        case deniedStatus: .denied
        case notAskedStatus: .notAsked
        case notRunningStatus: .notRunning
        default: .unknown(status)
        }
    }

    /// The state as the log names it.
    public var logName: String {
        switch self {
        case .granted: "allowed"
        case .denied: "denied"
        case .notAsked: "not asked"
        case .notRunning: "not running"
        case .unknown(let status): "status \(status)"
        }
    }
}

/// What NookBar remembers of a permission in `settings.json`: whether it asked macOS for it, and whether a check ever
/// saw it granted.
public struct PermissionRecord: Equatable, Sendable {
    public var asked: Bool
    public var seenGranted: Bool
    /// The fields of the record this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(asked: Bool = false, seenGranted: Bool = false, otherFields: [String: JSONValue] = [:]) {
        self.asked = asked
        self.seenGranted = seenGranted
        self.otherFields = otherFields
    }
}

/// A permission as Settings and the welcome window show it (PERM-02, PERM-08).
public enum PermissionState: String, Sendable {
    case granted
    /// NookBar has not asked, and no check has seen it granted.
    case notDetermined = "not-determined"
    /// NookBar asked, and macOS has not granted it.
    case denied
    /// A check saw it granted earlier, and it is not granted now: it was turned off in System Settings, or NookBar was
    /// signed again and macOS no longer matches the grant to it.
    case revoked
    /// A configuration profile keeps it from being granted (PERM-02): Location and Bluetooth only.
    case restricted
    /// No rule needs it (PERM-05): Location and Bluetooth only, while they are not granted.
    case notNeeded = "not-needed"

    /// macOS's answer to a check that never prompts, read with what NookBar remembers.
    public static func of(granted: Bool, record: PermissionRecord) -> PermissionState {
        if granted {
            return .granted
        }
        if record.seenGranted {
            return .revoked
        }
        return record.asked ? .denied : .notDetermined
    }

    /// Location's or Bluetooth's state (R7 of slice 9), in this order: granted, restricted, not needed, turned off,
    /// denied, not determined.
    public static func of(
        _ authorization: PermissionAuthorization, record: PermissionRecord, needed: Bool
    ) -> PermissionState {
        switch authorization {
        case .granted: return .granted
        case .restricted: return .restricted
        case .notGranted, .notDetermined, .denied:
            if !needed {
                return .notNeeded
            }
            if record.seenGranted {
                return .revoked
            }
            switch authorization {
            case .denied: return .denied
            case .notDetermined: return .notDetermined
            default: return record.asked ? .denied : .notDetermined
            }
        }
    }
}

/// What NookBar remembers of each permission: `settings.json`'s `permissions`.
public struct PermissionHistory: Equatable, Sendable {
    public var accessibility: PermissionRecord
    public var screenRecording: PermissionRecord
    public var location: PermissionRecord
    public var bluetooth: PermissionRecord
    /// The permissions this build does not know, such as those a later slice adds, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(
        accessibility: PermissionRecord = PermissionRecord(), screenRecording: PermissionRecord = PermissionRecord(),
        location: PermissionRecord = PermissionRecord(), bluetooth: PermissionRecord = PermissionRecord(),
        otherFields: [String: JSONValue] = [:]
    ) {
        self.accessibility = accessibility
        self.screenRecording = screenRecording
        self.location = location
        self.bluetooth = bluetooth
        self.otherFields = otherFields
    }

    public subscript(permission: Permission) -> PermissionRecord {
        get {
            switch permission {
            case .accessibility: accessibility
            case .screenRecording: screenRecording
            case .location: location
            case .bluetooth: bluetooth
            }
        }
        set {
            switch permission {
            case .accessibility: accessibility = newValue
            case .screenRecording: screenRecording = newValue
            case .location: location = newValue
            case .bluetooth: bluetooth = newValue
            }
        }
    }
}

/// NookBar as a login item, as `SMAppService` reports it (LOGIN-01).
public enum LoginItemStatus: String, Sendable {
    case enabled
    case notRegistered = "not-registered"
    case requiresApproval = "requires-approval"
    case notFound = "not-found"
}

extension PermissionRecord: Codable {
    private enum CodingKeys: String, CodingKey {
        case asked, seenGranted
    }

    /// A missing or unreadable value reads as false.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            asked: (try? container.decodeIfPresent(Bool.self, forKey: .asked)) ?? false,
            seenGranted: (try? container.decodeIfPresent(Bool.self, forKey: .seenGranted)) ?? false,
            otherFields: JSONValue.otherFields(in: decoder, besides: ["asked", "seenGranted"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(asked, forKey: .asked)
        try container.encode(seenGranted, forKey: .seenGranted)
    }
}

extension PermissionHistory: Codable {
    private enum CodingKeys: String, CodingKey {
        case accessibility
        case screenRecording = "screen-recording"
        case location
        case bluetooth
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func record(_ key: CodingKeys) -> PermissionRecord {
            (try? container.decodeIfPresent(PermissionRecord.self, forKey: key)) ?? PermissionRecord()
        }
        self.init(
            accessibility: record(.accessibility), screenRecording: record(.screenRecording),
            location: record(.location), bluetooth: record(.bluetooth),
            otherFields: JSONValue.otherFields(
                in: decoder, besides: ["accessibility", "screen-recording", "location", "bluetooth"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(accessibility, forKey: .accessibility)
        try container.encode(screenRecording, forKey: .screenRecording)
        try container.encode(location, forKey: .location)
        try container.encode(bluetooth, forKey: .bluetooth)
    }
}
