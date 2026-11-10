import Foundation

/// Where a command came from, as the log names it (AUTO-06).
public enum CommandSource: String, Sendable {
    case url
    case appleScript
    case shortcuts
    case hotkey
    case menu
    case rule
    /// Settings › Rules' Run (R8 of slice 12).
    case settings
}

/// The profile an outside command names: by name, which `NameMatch` resolves, or by ID.
public enum ProfileReference: Equatable, Sendable {
    case name(String)
    case id(UUID)
}

/// What AppleScript, Shortcuts and `nookbar://` links may ask of NookBar (AUTO-08). The set is closed: no command
/// removes items, creates, edits, approves or runs a rule's shell command, or exports data (AUTO-06).
public enum Command: Equatable, Sendable {
    case toggle(Zone)
    /// Shows a zone for a number of seconds, through a lease (RULE-09).
    case show(Zone, seconds: Int)
    case hide
    case openSecondaryBar
    case openQuickSearch
    case openSettings(SettingsSection)
    case toggleFocusMode
    case switchProfile(ProfileReference)
    /// AppleScript and Shortcuts only.
    case clickItem(name: String, secondary: Bool)
    /// Shortcuts' Click Menu Bar Item: an item by the key its entity keeps, which Quick Search must still list (R6 of
    /// slice 12).
    case clickItemKey(ItemKey, secondary: Bool)
    /// AppleScript only.
    case listItems

    public enum Kind: String, CaseIterable, Sendable {
        case toggle, show, hide, bar, search, settings, focus, profile, clickItem, listItems
    }

    /// How long `nookbar://show` keeps a zone open without `seconds`, as App Intents' Show All Menu Bar Items does.
    public static let defaultShowSeconds = 10
    public static let showSeconds = 1...3600

    /// What the log names a command by: never its item or profile name (AUTO-06).
    public var kind: Kind {
        switch self {
        case .toggle: .toggle
        case .show: .show
        case .hide: .hide
        case .openSecondaryBar: .bar
        case .openQuickSearch: .search
        case .openSettings: .settings
        case .toggleFocusMode: .focus
        case .switchProfile: .profile
        case .clickItem, .clickItemKey: .clickItem
        case .listItems: .listItems
        }
    }

    /// Reads a `nookbar://` link (AUTO-03, AUTO-04), or nil when it is not one of the links NookBar handles. An unknown
    /// parameter is ignored; a known one with a wrong value makes the link invalid, except an unknown `section`, which
    /// opens General. `toggle` and `show` use Hidden without `zone`; `show` lasts 10 s without `seconds`.
    public init?(link: URL) {
        guard link.scheme?.lowercased() == "nookbar",
            let components = URLComponents(url: link, resolvingAgainstBaseURL: false),
            let host = components.host?.lowercased(),
            components.path.isEmpty || components.path == "/"
        else { return nil }
        var query: [String: String] = [:]
        for item in components.queryItems ?? [] where query[item.name] == nil {
            query[item.name] = item.value ?? ""
        }
        switch host {
        case "toggle":
            guard let zone = Self.zone(query["zone"]) else { return nil }
            self = .toggle(zone)
        case "show":
            guard let zone = Self.zone(query["zone"]), let seconds = Self.seconds(query["seconds"]) else { return nil }
            self = .show(zone, seconds: seconds)
        case "hide": self = .hide
        case "bar": self = .openSecondaryBar
        case "search": self = .openQuickSearch
        case "settings":
            self = .openSettings(query["section"].flatMap { SettingsSection(rawValue: $0.lowercased()) } ?? .general)
        case "focus": self = .toggleFocusMode
        case "profile":
            if let id = query["id"] {
                guard let uuid = UUID(uuidString: id) else { return nil }
                self = .switchProfile(.id(uuid))
            } else if let name = query["name"], !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self = .switchProfile(.name(name))
            } else {
                return nil
            }
        default:
            return nil
        }
    }

    /// Hidden when the link names no zone; nil for a zone a link may not open.
    private static func zone(_ value: String?) -> Zone? {
        switch value?.lowercased() {
        case nil, "hidden": .hidden
        case "always-hidden": .alwaysHidden
        default: nil
        }
    }

    /// `defaultShowSeconds` when the link gives none; nil when the value is not a whole number.
    private static func seconds(_ value: String?) -> Int? {
        guard let value else { return defaultShowSeconds }
        let digits = value.hasPrefix("-") ? value.dropFirst() : Substring(value)
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber) else { return nil }
        let number = Int(value) ?? (value.hasPrefix("-") ? Int.min : Int.max)
        return min(max(number, showSeconds.lowerBound), showSeconds.upperBound)
    }
}

/// How AppleScript, Shortcuts and links pick an item or profile by name (AUTO-05).
public enum NameMatch {
    /// The one candidate `name` means: the only exact match, ignoring case and diacritics, with `đ` as `d`, else the
    /// only candidate whose name starts with it. A blank name, no match or two matches choose nothing, so a script
    /// never acts on a guess.
    public static func choose<ID>(_ name: String, among candidates: [(id: ID, name: String)]) -> ID? {
        let wanted = folded(name)
        guard !wanted.isEmpty else { return nil }
        let names = candidates.map { (id: $0.id, name: folded($0.name)) }
        let exact = names.filter { $0.name == wanted }
        if !exact.isEmpty {
            return exact.count == 1 ? exact[0].id : nil
        }
        let prefixed = names.filter { $0.name.hasPrefix(wanted) }
        return prefixed.count == 1 ? prefixed[0].id : nil
    }

    /// `text` trimmed, without case or diacritics, with `đ` and `Đ` as `d`.
    static func folded(_ text: String) -> String {
        text.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
