import Foundation

/// One display's own style (STYLE-05, R4 of slice 11), keyed by the display's UUID, with the name macOS gives it for
/// Settings only: never logged or copied (DIAG-03).
public struct DisplayStyle: Equatable, Sendable {
    public var display: DisplayKey
    public var name: String?
    public var style: MenuBarStyle
    /// The fields this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(display: DisplayKey, name: String? = nil, style: MenuBarStyle, otherFields: [String: JSONValue] = [:]) {
        self.display = display
        self.name = name
        self.style = style
        self.otherFields = otherFields
    }
}

/// The menu bar's styles in `settings.json` (STYLE-05, STYLE-08, STYLE-10, R4, R7 of slice 11): one shared style, and
/// when `perDisplay` is on, each display's own, at most `mostDisplays`, the one edited last first.
public struct StyleSettings: Equatable, Sendable {
    public static let mostDisplays = 16

    public var shared: MenuBarStyle
    public var perDisplay: Bool
    public private(set) var displays: [DisplayStyle]
    /// How the style lays out across the bar (`SPEC-FURL-2026-11-18-002` R1).
    public var layoutMode: StyleLayoutMode
    /// A pill behind each visible item instead of one bar (STYLE-09, R4 of slice 14), synchronized two-way with
    /// `layoutMode` (`SPEC-FURL-2026-11-18-002` R1, U2).
    public var pills: Bool {
        get { layoutMode == .pills }
        set {
            if newValue {
                layoutMode = .pills
            } else if layoutMode == .pills {
                layoutMode = .fullBar
            }
        }
    }
    /// The contrast check measures the bar with a screenshot without NookBar's windows (STYLE-16, R5 of slice 14).
    public var measureMenuBar: Bool
    /// The fields this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    /// `displays`, the first entry of each display, the first `mostDisplays` of them.
    public init(
        shared: MenuBarStyle = .macOSLook, perDisplay: Bool = false, displays: [DisplayStyle] = [],
        pills: Bool = false, layoutMode: StyleLayoutMode? = nil, measureMenuBar: Bool = false,
        otherFields: [String: JSONValue] = [:]
    ) {
        self.shared = shared
        self.perDisplay = perDisplay
        self.layoutMode = layoutMode ?? (pills ? .pills : .fullBar)
        self.measureMenuBar = measureMenuBar
        var seen: Set<DisplayKey> = []
        self.displays = Array(displays.filter { seen.insert($0.display).inserted }.prefix(Self.mostDisplays))
        self.otherFields = otherFields
    }

    /// The style `display` paints: its own while `perDisplay` is on and it has one, else the shared one (R4).
    public func style(for display: DisplayKey?) -> MenuBarStyle {
        guard perDisplay, let display, let own = displays.first(where: { $0.display == display }) else { return shared }
        return own.style
    }

    /// `display`'s own style, nil without one.
    public func ownStyle(for display: DisplayKey) -> MenuBarStyle? {
        displays.first { $0.display == display }?.style
    }

    /// Sets `style` for `display`, which moves its entry to the front with `name`, or the shared style when `display` is
    /// nil; the entry edited longest ago goes when there are more than `mostDisplays` (R4, Q7).
    public mutating func set(_ style: MenuBarStyle, for display: DisplayKey?, name: String?) {
        guard let display else {
            shared = style
            return
        }
        let old = displays.first { $0.display == display }
        var entry = DisplayStyle(
            display: display, name: name ?? old?.name, style: style, otherFields: old?.otherFields ?? [:])
        if entry.name?.isEmpty == true { entry.name = nil }
        displays = Array(([entry] + displays.filter { $0.display != display }).prefix(Self.mostDisplays))
    }

    /// Use the macOS Look (R7.b, Q6, SPEC-002 R3): the shared style goes back to Apple's look, layoutMode returns to
    /// `.fullBar`, and each display's own style is no longer used; the saved ones stay for when the user turns styles
    /// per display on again.
    public mutating func useMacOSLook() {
        shared = .macOSLook
        perDisplay = false
        layoutMode = .fullBar
    }

    /// Whether some display without a notch could paint with these settings.
    public var isOn: Bool {
        shared.isActive || (perDisplay && displays.contains { $0.style.isActive })
    }

    /// Fast pre-display gate: false when Apple's look and no `blackoutNotch` are set (`SPEC-FURL-2026-11-18-002` R1).
    public var mayPaint: Bool {
        isOn || shared.blackoutNotch || (perDisplay && displays.contains { $0.style.blackoutNotch })
    }

    /// Whether any display in `displays` paints with these settings (`SPEC-FURL-2026-11-18-002` R1).
    public func isOn(displays: [DisplayMetrics]) -> Bool {
        if isOn { return true }
        return displays.contains { display in
            style(for: display.key).paints(hasNotch: MenuBarGeometry.notchSpan(of: display) != nil)
        }
    }
}

extension DisplayStyle: Codable {
    private enum CodingKeys: String, CodingKey {
        case display, name, style
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = ((try? container.decodeIfPresent(String.self, forKey: .name)) ?? nil).map { String($0.prefix(256)) }
        self.init(
            display: try container.decode(DisplayKey.self, forKey: .display), name: name,
            style: ((try? container.decodeIfPresent(MenuBarStyle.self, forKey: .style)) ?? nil) ?? .macOSLook,
            otherFields: JSONValue.otherFields(in: decoder, besides: ["display", "name", "style"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(display, forKey: .display)
        try container.encodeIfPresent(name, forKey: .name)
        try container.encode(style, forKey: .style)
    }
}

extension StyleSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case style, perDisplay, displays, pills, layoutMode, measureMenuBar
    }

    /// A missing or unreadable value reads as its default; an entry whose display is not a UUID is dropped.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let entries = ((try? container.decodeIfPresent(Lenient<DisplayStyle>.self, forKey: .displays)) ?? nil)?.elements
        let pills = ((try? container.decodeIfPresent(Bool.self, forKey: .pills)) ?? nil) ?? false
        let mode = (try? container.decodeIfPresent(StyleLayoutMode.self, forKey: .layoutMode)) ?? nil
        self.init(
            shared: ((try? container.decodeIfPresent(MenuBarStyle.self, forKey: .style)) ?? nil) ?? .macOSLook,
            perDisplay: ((try? container.decodeIfPresent(Bool.self, forKey: .perDisplay)) ?? nil) ?? false,
            displays: entries ?? [],
            pills: pills,
            layoutMode: mode,
            measureMenuBar: ((try? container.decodeIfPresent(Bool.self, forKey: .measureMenuBar)) ?? nil) ?? false,
            otherFields: JSONValue.otherFields(
                in: decoder, besides: ["style", "perDisplay", "displays", "pills", "layoutMode", "measureMenuBar"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(shared, forKey: .style)
        try container.encode(perDisplay, forKey: .perDisplay)
        try container.encode(displays, forKey: .displays)
        try container.encode(pills, forKey: .pills)
        if layoutMode != .fullBar {
            try container.encode(layoutMode, forKey: .layoutMode)
        }
        try container.encode(measureMenuBar, forKey: .measureMenuBar)
    }
}
