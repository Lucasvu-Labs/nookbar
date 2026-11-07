/// A permission NookBar may ask macOS for (PERM-01, PERM-02). Each joins with the first feature that needs it
/// (ADR-FURL-2026-11-07-001): Location and Bluetooth come with the Wi-Fi and Bluetooth rules (slice 9).
public enum Permission: String, CaseIterable, Sendable {
    case accessibility
    case screenRecording = "screen-recording"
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
}

/// What NookBar remembers of each permission: `settings.json`'s `permissions`.
public struct PermissionHistory: Equatable, Sendable {
    public var accessibility: PermissionRecord
    public var screenRecording: PermissionRecord
    /// The permissions this build does not know, such as those a later slice adds, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(
        accessibility: PermissionRecord = PermissionRecord(), screenRecording: PermissionRecord = PermissionRecord(),
        otherFields: [String: JSONValue] = [:]
    ) {
        self.accessibility = accessibility
        self.screenRecording = screenRecording
        self.otherFields = otherFields
    }

    public subscript(permission: Permission) -> PermissionRecord {
        get {
            switch permission {
            case .accessibility: accessibility
            case .screenRecording: screenRecording
            }
        }
        set {
            switch permission {
            case .accessibility: accessibility = newValue
            case .screenRecording: screenRecording = newValue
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
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            accessibility: (try? container.decodeIfPresent(PermissionRecord.self, forKey: .accessibility))
                ?? PermissionRecord(),
            screenRecording: (try? container.decodeIfPresent(PermissionRecord.self, forKey: .screenRecording))
                ?? PermissionRecord(),
            otherFields: JSONValue.otherFields(in: decoder, besides: ["accessibility", "screen-recording"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(accessibility, forKey: .accessibility)
        try container.encode(screenRecording, forKey: .screenRecording)
    }
}
