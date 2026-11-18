/// What a click on NookBar's icon does (HIDE-02).
public enum IconClick {
    public enum Button: Sendable {
        case left
        case right
    }

    public enum Action: Equatable, Sendable {
        case toggleHidden
        case toggleAlwaysHidden
        case openMenu
    }

    /// A plain left click toggles Hidden and an Option-click Always hidden; a right click, or a left click with Control,
    /// opens the menu.
    public static func action(button: Button, option: Bool, control: Bool) -> Action {
        switch button {
        case .right: .openMenu
        case .left: control ? .openMenu : option ? .toggleAlwaysHidden : .toggleHidden
        }
    }
}

/// How NookBar draws its icon (HIDE-26): its own logo, or an SF Symbol, of which only the chevron turns.
public enum IconStyle: String, CaseIterable, Sendable {
    case nookBar = "nookbar"
    case chevron
    case ellipsis
    case lines
    case sparkles
    case circle
    case bolt
    case flame
    case star
    case moon
    case wand
    case cat

    public static let `default` = IconStyle.nookBar

    /// The SF Symbol the style draws; nil for NookBar's logo, which the app carries.
    public var symbolName: String? {
        switch self {
        case .nookBar: nil
        case .chevron: "chevron.left"
        case .ellipsis: "ellipsis"
        case .lines: "line.3.horizontal"
        case .sparkles: "sparkles"
        case .circle: "circle.grid.2x1.fill"
        case .bolt: "bolt.fill"
        case .flame: "flame.fill"
        case .star: "star.fill"
        case .moon: "moon.stars.fill"
        case .wand: "wand.and.sparkles"
        case .cat: "cat.fill"
        }
    }

    /// Whether the icon turns half a turn as Hidden opens (HIDE-28).
    public var turns: Bool {
        self == .chevron
    }
}

extension IconStyle: Codable {
    /// An unknown value, as a hand-edited file may hold, reads as the logo.
    public init(from decoder: any Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = IconStyle(rawValue: name) ?? .default
    }
}
