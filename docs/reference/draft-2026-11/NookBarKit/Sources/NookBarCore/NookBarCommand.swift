import Foundation

/// What a `furl://` link asks for (AUTO-03). Links never remove or rearrange anything; the strongest one shows a
/// zone for a while or switches to a profile the user made.
public enum FurlCommand: Equatable, Sendable {
    case toggle(MenuBarZone)
    /// Shows a zone; with `seconds` it closes again after that long.
    case show(MenuBarZone, seconds: TimeInterval?)
    case hide
    case quickSearch
    case secondaryBar
    case profile(ProfileReference)
    /// Opens Settings, at a section when one is named (`general`, `menuBar`, `rules`…).
    case settings(section: String?)
    case focusMode

    public enum ProfileReference: Equatable, Sendable {
        case id(UUID)
        case name(String)
    }

    /// `furl://toggle`, `furl://toggle?zone=always-hidden`, `furl://show?zone=hidden&seconds=10`, `furl://hide`,
    /// `furl://search`, `furl://bar`, `furl://profile?name=Work` (or `?id=`), `furl://settings?section=rules`,
    /// `furl://focus`.
    public init?(url: URL) {
        guard
            let scheme = url.scheme?.lowercased(),
            scheme == "furl" || scheme == "nookbar",
            let host = url.host()?.lowercased()
        else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(
            items.map { ($0.name.lowercased(), $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        func zone() -> MenuBarZone? {
            switch query["zone"]?.lowercased() {
            case nil, "", "hidden": .hidden
            case "always-hidden", "alwayshidden": .alwaysHidden
            default: nil
            }
        }
        switch host {
        case "toggle":
            guard let zone = zone() else { return nil }
            self = .toggle(zone)
        case "show":
            guard let zone = zone() else { return nil }
            let seconds = query["seconds"].flatMap(Double.init).flatMap { $0.isFinite ? min(max($0, 1), 3_600) : nil }
            self = .show(zone, seconds: seconds)
        case "hide":
            self = .hide
        case "search", "quick-search":
            self = .quickSearch
        case "bar", "secondary-bar":
            self = .secondaryBar
        case "profile":
            if let id = query["id"].flatMap(UUID.init(uuidString:)) {
                self = .profile(.id(id))
            } else if let name = query["name"]?.trimmingCharacters(in: .whitespaces), !name.isEmpty, name.count <= 64 {
                self = .profile(.name(name))
            } else {
                return nil
            }
        case "settings", "preferences":
            let section = query["section"].flatMap { $0.isEmpty || $0.count > 32 ? nil : $0 }
            self = .settings(section: section)
        case "focus", "focus-mode":
            self = .focusMode
        default:
            return nil
        }
    }
}
