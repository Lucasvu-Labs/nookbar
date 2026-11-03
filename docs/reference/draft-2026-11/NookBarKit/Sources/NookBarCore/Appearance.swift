import Foundation

/// An sRGB colour with alpha, stored in settings.
public struct RGBAColor: Codable, Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = clamped(red, to: 0...1)
        self.green = clamped(green, to: 0...1)
        self.blue = clamped(blue, to: 0...1)
        self.alpha = clamped(alpha, to: 0...1, otherwise: 1)
    }

    /// Values from a file go through the same limits as values from the editor.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            red: try values.decode(Double.self, forKey: .red), green: try values.decode(Double.self, forKey: .green),
            blue: try values.decode(Double.self, forKey: .blue),
            alpha: try values.decodeIfPresent(Double.self, forKey: .alpha) ?? 1)
    }

    public static let black = RGBAColor(red: 0, green: 0, blue: 0)
    public static let white = RGBAColor(red: 1, green: 1, blue: 1)

    /// WCAG relative luminance.
    public var luminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio, from 1 to 21.
    public func contrast(with other: RGBAColor) -> Double {
        let lighter = max(luminance, other.luminance)
        let darker = min(luminance, other.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

/// What Furl paints behind the menu bar (STYLE-02).
public enum MenuBarFill: Codable, Equatable, Hashable, Sendable {
    case none
    case solid(RGBAColor)
    case gradient(RGBAColor, RGBAColor)
    /// The system's translucent material.
    case vibrancy

    /// The colour icons sit on, averaged for gradients; `nil` when the system's own background shows.
    public var effectiveColor: RGBAColor? {
        switch self {
        case .none, .vibrancy: nil
        case .solid(let color): color
        case .gradient(let first, let second):
            RGBAColor(
                red: (first.red + second.red) / 2, green: (first.green + second.green) / 2,
                blue: (first.blue + second.blue) / 2, alpha: (first.alpha + second.alpha) / 2)
        }
    }
}

/// The menu bar's look on one display.
public struct MenuBarStyle: Codable, Equatable, Hashable, Sendable {
    public var fill: MenuBarFill
    /// Rounded corners for the painted bar, 0 to 20 points (STYLE-03).
    public var cornerRadius: Double
    public var borderWidth: Double
    public var borderColor: RGBAColor
    /// A soft shadow under the bar (STYLE-04).
    public var shadow: Bool
    /// Rounded pills behind the items instead of one bar.
    public var separatePills: Bool

    public init(
        fill: MenuBarFill = .none, cornerRadius: Double = 0, borderWidth: Double = 0,
        borderColor: RGBAColor = RGBAColor(red: 1, green: 1, blue: 1, alpha: 0.25), shadow: Bool = false,
        separatePills: Bool = false
    ) {
        self.fill = fill
        self.cornerRadius = clamped(cornerRadius, to: 0...20)
        self.borderWidth = clamped(borderWidth, to: 0...3)
        self.borderColor = borderColor
        self.shadow = shadow
        self.separatePills = separatePills
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = MenuBarStyle()
        self.init(
            fill: try values.decodeIfPresent(MenuBarFill.self, forKey: .fill) ?? defaults.fill,
            cornerRadius: try values.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? defaults.cornerRadius,
            borderWidth: try values.decodeIfPresent(Double.self, forKey: .borderWidth) ?? defaults.borderWidth,
            borderColor: try values.decodeIfPresent(RGBAColor.self, forKey: .borderColor) ?? defaults.borderColor,
            shadow: try values.decodeIfPresent(Bool.self, forKey: .shadow) ?? defaults.shadow,
            separatePills: try values.decodeIfPresent(Bool.self, forKey: .separatePills) ?? defaults.separatePills)
    }

    /// Off means Furl paints nothing and the system's menu bar shows as it is (STYLE-08).
    public var isActive: Bool {
        fill != .none || borderWidth > 0 || shadow || separatePills
    }

    /// Menu bar icons are drawn white on a dark menu bar and black on a light one. Returns `true` when the fill
    /// would leave too little contrast with that colour (STYLE-06).
    public func hasPoorContrast(menuBarIsDark: Bool) -> Bool {
        guard let color = fill.effectiveColor, color.alpha > 0.3 else { return false }
        return color.contrast(with: menuBarIsDark ? .white : .black) < 3
    }
}

/// Styles for all displays, or one per display (STYLE-05).
public struct StyleSettings: Codable, Equatable, Hashable, Sendable {
    public var shared: MenuBarStyle
    public var perDisplay: [String: MenuBarStyle]
    public var usesPerDisplay: Bool

    public init(
        shared: MenuBarStyle = MenuBarStyle(), perDisplay: [String: MenuBarStyle] = [:], usesPerDisplay: Bool = false
    ) {
        self.shared = shared
        self.perDisplay = perDisplay
        self.usesPerDisplay = usesPerDisplay
    }

    public func style(forDisplay key: String) -> MenuBarStyle {
        usesPerDisplay ? perDisplay[key] ?? shared : shared
    }
}

/// `value` kept inside `range`; anything that is not a finite number becomes `otherwise`.
func clamped(_ value: Double, to range: ClosedRange<Double>, otherwise: Double? = nil) -> Double {
    guard value.isFinite else { return otherwise ?? range.lowerBound }
    return min(max(value, range.lowerBound), range.upperBound)
}
