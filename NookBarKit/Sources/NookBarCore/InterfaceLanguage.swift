import Foundation

/// A choice in Settings › General › Language (ADR-WS-2026-10-22-004).
public enum InterfaceLanguage: Hashable, Sendable {
    /// Same as macOS: NookBar's own defaults hold no `AppleLanguages` key.
    case system
    /// One of the languages the app bundle ships, as a language code such as `en` or `vi`.
    case language(String)

    /// The `AppleLanguages` value to store for this choice, or nil to remove the key.
    public var appleLanguages: [String]? {
        switch self {
        case .system: nil
        case .language(let code): [code]
        }
    }

    /// The choices the picker offers: Same as macOS first, then every language the bundle ships.
    public static func options(shipped: [String]) -> [InterfaceLanguage] {
        [.system] + Set(shipped).sorted().map(InterfaceLanguage.language)
    }

    /// The choice that the `AppleLanguages` value in NookBar's own defaults stands for. Its first language counts, with
    /// or without a region (`vi-VN` is Tiếng Việt); a language the bundle does not ship counts as Same as macOS.
    public static func current(appleLanguages: [String]?, shipped: [String]) -> InterfaceLanguage {
        guard let preferred = appleLanguages?.first else { return .system }
        if shipped.contains(preferred) {
            return .language(preferred)
        }
        let base = String(preferred.prefix { $0 != "-" && $0 != "_" })
        return shipped.contains(base) ? .language(base) : .system
    }

    /// A language's name in that language, such as "English" or "Tiếng Việt".
    public static func nativeName(of code: String) -> String {
        let locale = Locale(identifier: code)
        guard let name = locale.localizedString(forLanguageCode: code), let first = name.first else { return code }
        return String(first).uppercased(with: locale) + name.dropFirst()
    }
}
