import Foundation

/// An sRGB colour with alpha, as the menu bar's style keeps it (STYLE-02, R3 of slice 11): each channel from 0 to 1.
/// A value outside that range is clamped, and one that is not a finite number reads as 0, or as 1 for alpha, so that a
/// hand-edited file never breaks the style (R3.e).
public struct StyleColor: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = Self.channel(red)
        self.green = Self.channel(green)
        self.blue = Self.channel(blue)
        self.alpha = Self.channel(alpha, otherwise: 1)
    }

    public static let black = StyleColor(red: 0, green: 0, blue: 0)
    public static let white = StyleColor(red: 1, green: 1, blue: 1)

    /// The grey whose WCAG relative luminance is `luminance`, opaque.
    public static func gray(luminance: Double) -> StyleColor {
        let value = channel(luminance)
        let encoded = value <= 0.003_130_8 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
        return StyleColor(red: encoded, green: encoded, blue: encoded)
    }

    /// WCAG 2's relative luminance, from 0 for black to 1 for white; alpha is not part of it.
    public var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.040_45 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 2's contrast ratio with `other`, from 1 to 21.
    public func contrast(with other: StyleColor) -> Double {
        let lighter = max(luminance, other.luminance)
        let darker = min(luminance, other.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// This colour drawn over the opaque `backdrop`, as source-over in sRGB.
    public func composited(over backdrop: StyleColor) -> StyleColor {
        StyleColor(
            red: red * alpha + backdrop.red * (1 - alpha), green: green * alpha + backdrop.green * (1 - alpha),
            blue: blue * alpha + backdrop.blue * (1 - alpha))
    }

    /// `value` within 0 to 1; `otherwise` when it is not a finite number.
    static func channel(_ value: Double, otherwise: Double = 0) -> Double {
        guard value.isFinite else { return otherwise }
        return min(max(value, 0), 1)
    }
}

extension StyleColor: Codable {
    private enum CodingKeys: String, CodingKey {
        case red, green, blue, alpha
    }

    /// A channel that is missing reads as 0 (alpha as 1); one that is not a number, or not one a Double holds (such as
    /// 1e999), as a number that is not finite (R3.e).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys, missing: Double) -> Double {
            guard container.contains(key) else { return missing }
            return ((try? container.decode(Double.self, forKey: key)) ?? nil) ?? .nan
        }
        self.init(
            red: value(.red, missing: 0), green: value(.green, missing: 0), blue: value(.blue, missing: 0),
            alpha: value(.alpha, missing: 1))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(red, forKey: .red)
        try container.encode(green, forKey: .green)
        try container.encode(blue, forKey: .blue)
        try container.encode(alpha, forKey: .alpha)
    }
}

/// The system materials a fill can take (STYLE-02, Q4 of slice 11).
public enum StyleMaterial: String, CaseIterable, Codable, Sendable {
    case menu
    case sidebar
    case hud
    case underWindow = "under-window"
}

/// Liquid Glass's two looks (STYLE-13).
public enum GlassStyle: String, CaseIterable, Codable, Sendable {
    case regular
    case clear
}

/// What a style fills the bar with (STYLE-02, STYLE-13).
public enum StyleFill: Hashable, Sendable {
    case none
    case solid(StyleColor)
    /// From the left colour to the right one.
    case gradient(StyleColor, StyleColor)
    case material(StyleMaterial)
    case glass(GlassStyle, tint: StyleColor?)

    /// The fill's kind, which Settings' picker and the log name.
    public enum Kind: String, CaseIterable, Sendable {
        case none, solid, gradient, material, glass
    }

    public var kind: Kind {
        switch self {
        case .none: .none
        case .solid: .solid
        case .gradient: .gradient
        case .material: .material
        case .glass: .glass
        }
    }

    /// The fill of `kind`, keeping what this fill has that the kind can use: its colours for a solid or a gradient.
    public func changed(to kind: Kind) -> StyleFill {
        let colors = self.colors
        switch kind {
        case .none: return .none
        case .solid: return .solid(colors.first ?? StyleFill.defaultColor)
        case .gradient:
            return .gradient(
                colors.first ?? StyleFill.defaultColor, colors.count > 1 ? colors[1] : StyleFill.defaultSecondColor)
        case .material:
            if case .material = self { return self }
            return .material(.menu)
        case .glass:
            if case .glass = self { return self }
            return .glass(.regular, tint: nil)
        }
    }

    /// The colours a solid or a gradient fill has, left to right.
    public var colors: [StyleColor] {
        switch self {
        case .solid(let color): [color]
        case .gradient(let left, let right): [left, right]
        case .glass(_, let tint?): [tint]
        default: []
        }
    }

    /// The colour a new solid fill or gradient starts with: a dark grey, translucent, paired with Studio Cobalt slate.
    public static let defaultColor = StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6)
    public static let defaultSecondColor = StyleColor(red: 0.14, green: 0.28, blue: 0.46, alpha: 0.6)
}

extension StyleFill: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, color, colors, material, glass, tint
    }

    /// An unknown kind reads as none; a missing colour as the default one, a missing material as Menu and a missing
    /// glass as Regular.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = ((try? container.decodeIfPresent(String.self, forKey: .kind)) ?? nil).flatMap(Kind.init) ?? .none
        func color(_ key: CodingKeys) -> StyleColor? {
            (try? container.decodeIfPresent(StyleColor.self, forKey: key)) ?? nil
        }
        switch kind {
        case .none: self = .none
        case .solid: self = .solid(color(.color) ?? Self.defaultColor)
        case .gradient:
            let colors = ((try? container.decodeIfPresent([StyleColor].self, forKey: .colors)) ?? nil) ?? []
            self = .gradient(
                colors.first ?? Self.defaultColor, colors.count > 1 ? colors[1] : Self.defaultSecondColor)
        case .material:
            let material = ((try? container.decodeIfPresent(String.self, forKey: .material)) ?? nil)
                .flatMap(StyleMaterial.init)
            self = .material(material ?? .menu)
        case .glass:
            let glass = ((try? container.decodeIfPresent(String.self, forKey: .glass)) ?? nil).flatMap(GlassStyle.init)
            self = .glass(glass ?? .regular, tint: color(.tint))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind.rawValue, forKey: .kind)
        switch self {
        case .none: break
        case .solid(let color): try container.encode(color, forKey: .color)
        case .gradient(let left, let right): try container.encode([left, right], forKey: .colors)
        case .material(let material): try container.encode(material, forKey: .material)
        case .glass(let glass, let tint):
            try container.encode(glass, forKey: .glass)
            try container.encodeIfPresent(tint, forKey: .tint)
        }
    }
}

/// The shadow a style may draw under the bar (STYLE-04, R3, Q3 of slice 11): fixed, black, soft, and no deeper than the
/// 4 pt gap above the secondary bar (BAR-10), so that the bar's top edge sits below it.
public enum StyleShadow {
    /// How far the overlay reaches below the bar for the shadow.
    public static let extent = 4.0
    public static let blur = 3.0
    public static let opacity = 0.35
    /// How far the shadow falls below the bar's bottom edge.
    public static let offset = 1.0
}

/// How a style lays its bar out across a display (`SPEC-FURL-2026-11-18-002` R1).
public enum StyleLayoutMode: String, CaseIterable, Codable, Sendable {
    case fullBar = "full-bar"
    case splitBar = "split-bar"
    case pills = "pills"

    public var usesItemFrames: Bool {
        self == .pills || self == .splitBar
    }
}

/// Curated one-click appearance presets (`SPEC-NOOKBAR-2026-11-26-001` R1, `ADR-FURL-2026-11-26-003`).
public enum StylePreset: String, CaseIterable, Sendable {
    case macOSLook
    case studioCobalt
    case obsidianSplit
    case frostedPills
    case notchStealth
    case warmSunset

    public var style: MenuBarStyle {
        switch self {
        case .macOSLook:
            .macOSLook
        case .studioCobalt:
            MenuBarStyle(
                fill: .glass(.regular, tint: StyleColor(red: 0, green: 0.443, blue: 0.890, alpha: 0.38)),
                cornerRadius: 10, borderWidth: 0.5,
                borderColor: StyleColor(red: 1, green: 1, blue: 1, alpha: 0.28), shadow: true,
                horizontalInset: 6, verticalInset: 2)
        case .obsidianSplit:
            MenuBarStyle(
                fill: .solid(StyleColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 0.82)),
                cornerRadius: 11, borderWidth: 1,
                borderColor: StyleColor(red: 1, green: 1, blue: 1, alpha: 0.16), shadow: true,
                horizontalInset: 6, verticalInset: 3)
        case .frostedPills:
            MenuBarStyle(
                fill: .glass(.clear, tint: nil), cornerRadius: 8, borderWidth: 0.5,
                borderColor: StyleColor(red: 1, green: 1, blue: 1, alpha: 0.25))
        case .notchStealth:
            MenuBarStyle(blackoutNotch: true)
        case .warmSunset:
            MenuBarStyle(
                fill: .gradient(
                    StyleColor(red: 0.68, green: 0.30, blue: 0.12, alpha: 0.72),
                    StyleColor(red: 0.54, green: 0.20, blue: 0.14, alpha: 0.72)),
                cornerRadius: 10, borderWidth: 0.5,
                borderColor: StyleColor(red: 1, green: 0.85, blue: 0.75, alpha: 0.25), shadow: true,
                horizontalInset: 4, verticalInset: 2)
        }
    }

    public var layoutMode: StyleLayoutMode {
        switch self {
        case .obsidianSplit: .splitBar
        case .frostedPills: .pills
        case .macOSLook, .studioCobalt, .notchStealth, .warmSunset: .fullBar
        }
    }
}

/// One display's menu bar style (STYLE-02 to STYLE-04, R3 of slice 11).
public struct MenuBarStyle: Hashable, Sendable {
    public static let radii = 0.0...20.0
    public static let borderWidths = 0.0...3.0
    public static let horizontalInsets = 0.0...16.0
    public static let verticalInsets = 0.0...6.0

    public var fill: StyleFill
    /// Points, within `radii`.
    public var cornerRadius: Double {
        didSet { cornerRadius = Self.clamped(cornerRadius, to: Self.radii) }
    }
    /// Points, within `borderWidths`.
    public var borderWidth: Double {
        didSet { borderWidth = Self.clamped(borderWidth, to: Self.borderWidths) }
    }
    public var borderColor: StyleColor
    public var shadow: Bool
    /// Points, within `horizontalInsets`.
    public var horizontalInset: Double {
        didSet { horizontalInset = Self.clamped(horizontalInset, to: Self.horizontalInsets) }
    }
    /// Points, within `verticalInsets`.
    public var verticalInset: Double {
        didSet { verticalInset = Self.clamped(verticalInset, to: Self.verticalInsets) }
    }
    public var blackoutNotch: Bool

    public init(
        fill: StyleFill = .none, cornerRadius: Double = 0, borderWidth: Double = 0,
        borderColor: StyleColor = StyleColor(red: 1, green: 1, blue: 1, alpha: 0.25), shadow: Bool = false,
        horizontalInset: Double = 0, verticalInset: Double = 0, blackoutNotch: Bool = false
    ) {
        self.fill = fill
        self.cornerRadius = Self.clamped(cornerRadius, to: Self.radii)
        self.borderWidth = Self.clamped(borderWidth, to: Self.borderWidths)
        self.borderColor = borderColor
        self.shadow = shadow
        self.horizontalInset = Self.clamped(horizontalInset, to: Self.horizontalInsets)
        self.verticalInset = Self.clamped(verticalInset, to: Self.verticalInsets)
        self.blackoutNotch = blackoutNotch
    }

    /// Apple's look: no fill, no border, no shadow (STYLE-08).
    public static let macOSLook = MenuBarStyle()

    /// Whether the style paints anything without a notch: a fill, a border or a shadow.
    public var isActive: Bool {
        fill != .none || borderWidth > 0 || shadow
    }

    /// Whether the style paints on a display with or without a notch (`SPEC-FURL-2026-11-18-002` R1).
    public func paints(hasNotch: Bool) -> Bool {
        isActive || (blackoutNotch && hasNotch)
    }

    /// The radius drawn on a bar `height` points tall: never more than half of it (STYLE-03).
    public func cornerRadius(forBarHeight height: Double) -> Double {
        min(cornerRadius, max(height, 0) / 2)
    }

    /// `value` within `range`, and its lower end when it is not a finite number.
    static func clamped(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

extension MenuBarStyle: Codable {
    private enum CodingKeys: String, CodingKey {
        case fill, cornerRadius, borderWidth, borderColor, shadow, horizontalInset, verticalInset, blackoutNotch
    }

    /// A missing or unreadable value reads as its default, and the numbers are clamped (R3.e).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = MenuBarStyle()
        func number(_ key: CodingKeys, _ fallback: Double) -> Double {
            guard container.contains(key) else { return fallback }
            return ((try? container.decode(Double.self, forKey: key)) ?? nil) ?? .nan
        }
        self.init(
            fill: ((try? container.decodeIfPresent(StyleFill.self, forKey: .fill)) ?? nil) ?? defaults.fill,
            cornerRadius: number(.cornerRadius, defaults.cornerRadius),
            borderWidth: number(.borderWidth, defaults.borderWidth),
            borderColor: ((try? container.decodeIfPresent(StyleColor.self, forKey: .borderColor)) ?? nil)
                ?? defaults.borderColor,
            shadow: ((try? container.decodeIfPresent(Bool.self, forKey: .shadow)) ?? nil) ?? defaults.shadow,
            horizontalInset: number(.horizontalInset, defaults.horizontalInset),
            verticalInset: number(.verticalInset, defaults.verticalInset),
            blackoutNotch: ((try? container.decodeIfPresent(Bool.self, forKey: .blackoutNotch)) ?? nil)
                ?? defaults.blackoutNotch)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fill, forKey: .fill)
        try container.encode(cornerRadius, forKey: .cornerRadius)
        try container.encode(borderWidth, forKey: .borderWidth)
        try container.encode(borderColor, forKey: .borderColor)
        try container.encode(shadow, forKey: .shadow)
        if horizontalInset != 0 {
            try container.encode(horizontalInset, forKey: .horizontalInset)
        }
        if verticalInset != 0 {
            try container.encode(verticalInset, forKey: .verticalInset)
        }
        if blackoutNotch {
            try container.encode(blackoutNotch, forKey: .blackoutNotch)
        }
    }
}
