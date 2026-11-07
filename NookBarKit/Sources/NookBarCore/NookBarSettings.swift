/// The Settings window's own state: the section it shows and where it stands (SETT-02).
public struct SettingsWindowState: Equatable, Sendable {
    /// The smallest window a remembered frame may restore.
    public static let minimumWidth = 600.0
    public static let minimumHeight = 400.0
    /// No display is this large: a larger remembered frame was edited by hand.
    public static let largestSide = 20_000.0

    /// Whether `frame` may be restored: finite, at least the minimum and below `largestSide`.
    public static func isUsable(_ frame: ScreenRect) -> Bool {
        frame.isFinite && (minimumWidth...largestSide).contains(frame.width)
            && (minimumHeight...largestSide).contains(frame.height)
    }

    public var section: SettingsSection
    public var frame: ScreenRect?
    /// The fields of the window's state this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(section: SettingsSection = .general, frame: ScreenRect? = nil, otherFields: [String: JSONValue] = [:]) {
        self.section = section
        self.frame = frame
        self.otherFields = otherFields
    }
}

/// What `settings.json` holds (DATA-01, SETT-03). Each later slice adds its settings here with a default, so a file
/// from an earlier version still reads, and a field this build does not know stays in `otherFields`, so a file from a
/// later version keeps it.
public struct NookBarSettings: Equatable, Sendable {
    public static let schemaVersion = 1
    public static let defaults = NookBarSettings()

    public var settingsWindow: SettingsWindowState
    /// Where the welcome window stands (ONB-01). Reset All Settings keeps it (SETT-04).
    public var welcome: WelcomeState
    /// Which permissions NookBar asked for and saw granted (PERM-02). Reset All Settings keeps it (SETT-04).
    public var permissions: PermissionHistory
    /// The fields of `settings.json` this build does not know, such as those a newer build added, written back as
    /// they were (DATA-02).
    public var otherFields: [String: JSONValue]

    public init(
        settingsWindow: SettingsWindowState = SettingsWindowState(), welcome: WelcomeState = WelcomeState(),
        permissions: PermissionHistory = PermissionHistory(), otherFields: [String: JSONValue] = [:]
    ) {
        self.settingsWindow = settingsWindow
        self.welcome = welcome
        self.permissions = permissions
        self.otherFields = otherFields
    }
}

extension SettingsWindowState: Codable {
    private enum CodingKeys: String, CodingKey {
        case section, frame
    }

    /// An unknown section reads as General, and a frame `isUsable` refuses as none, so that a hand-edited file never
    /// breaks the window (SETT-03).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let section = (try? container.decodeIfPresent(String.self, forKey: .section)).flatMap {
            SettingsSection(rawValue: $0)
        }
        let frame = try? container.decodeIfPresent(ScreenRect.self, forKey: .frame)
        self.init(
            section: section ?? .general, frame: frame.flatMap { Self.isUsable($0) ? $0 : nil },
            otherFields: JSONValue.otherFields(in: decoder, besides: ["section", "frame"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(section, forKey: .section)
        try container.encodeIfPresent(frame, forKey: .frame)
    }
}

extension NookBarSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case settingsWindow, welcome, permissions
    }

    /// A missing or unreadable value reads as its default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let window = try? container.decodeIfPresent(SettingsWindowState.self, forKey: .settingsWindow)
        let welcome = try? container.decodeIfPresent(WelcomeState.self, forKey: .welcome)
        let permissions = try? container.decodeIfPresent(PermissionHistory.self, forKey: .permissions)
        self.init(
            settingsWindow: window ?? SettingsWindowState(),
            welcome: welcome ?? WelcomeState(),
            permissions: permissions ?? PermissionHistory(),
            otherFields: JSONValue.otherFields(in: decoder, besides: ["settingsWindow", "welcome", "permissions"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(settingsWindow, forKey: .settingsWindow)
        try container.encode(welcome, forKey: .welcome)
        try container.encode(permissions, forKey: .permissions)
    }
}
