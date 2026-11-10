import Foundation

extension Command {
    /// The `nookbar://` link that reads back as this command (AUTO-08), or nil for the commands only AppleScript and
    /// Shortcuts send.
    public var link: String? {
        switch self {
        case .toggle(.alwaysHidden): "nookbar://toggle?zone=always-hidden"
        case .toggle: "nookbar://toggle"
        case .show(let zone, let seconds):
            "nookbar://show?zone=\(zone == .alwaysHidden ? "always-hidden" : "hidden")&seconds=\(seconds)"
        case .hide: "nookbar://hide"
        case .openSecondaryBar: "nookbar://bar"
        case .openQuickSearch: "nookbar://search"
        case .openSettings(let section): "nookbar://settings?section=\(section.rawValue)"
        case .toggleFocusMode: "nookbar://focus"
        case .switchProfile(.id(let id)): "nookbar://profile?id=\(id.uuidString)"
        case .switchProfile(.name(let name)):
            name.addingPercentEncoding(withAllowedCharacters: .alphanumerics).map { "nookbar://profile?name=\($0)" }
        case .clickItem, .clickItemKey, .listItems: nil
        }
    }

    /// The links Settings › Rules lists (RULE-13, R10 of slice 9), in this order: the zones, the bar, Quick Search,
    /// Settings › Rules, Focus Mode, then one for each profile by its ID.
    public static func listed(profiles: [UUID]) -> [Command] {
        [
            .toggle(.hidden), .toggle(.alwaysHidden), .show(.hidden, seconds: defaultShowSeconds), .hide,
            .openSecondaryBar, .openQuickSearch, .openSettings(.rules), .toggleFocusMode,
        ] + profiles.map { .switchProfile(.id($0)) }
    }
}
