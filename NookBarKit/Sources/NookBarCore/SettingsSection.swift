/// Settings' sections in sidebar order (SETT-01). A section is listed only once its feature exists; the raw value is
/// the name `nookbar://settings?section=` uses.
public enum SettingsSection: String, Codable, CaseIterable, Sendable {
    case general
    case menuBar = "menu-bar"
    case secondaryBar = "secondary-bar"
    case rules
    case profiles
    case appearance
    case shortcuts
    case widgets
    case advanced
    case permissions
    case about
}
