/// Top-level workspace hubs in NookBar Studio (`SPEC-NOOKBAR-2026-11-26-001` R2, `ADR-FURL-2026-11-26-004`).
public enum SettingsWorkspace: String, CaseIterable, Sendable {
    case studio
    case look
    case automation
    case system

    public var sections: [SettingsSection] {
        switch self {
        case .studio: [.menuBar, .secondaryBar, .widgets]
        case .look: [.appearance, .profiles]
        case .automation: [.rules, .shortcuts]
        case .system: [.general, .permissions, .advanced, .about]
        }
    }
}

/// Settings' sections in legacy order (`SETT-01`, `SETT-02`). A section is listed only once its feature exists; the raw
/// value is the name `settings.json` stores and `nookbar://settings?section=` resolves.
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

    public var workspace: SettingsWorkspace {
        switch self {
        case .menuBar, .secondaryBar, .widgets: .studio
        case .appearance, .profiles: .look
        case .rules, .shortcuts: .automation
        case .general, .permissions, .advanced, .about: .system
        }
    }
}
