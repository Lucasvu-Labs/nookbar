import Foundation
import NookBarCore

/// The `AppleLanguages` key in one defaults domain: NookBar's own, or a test's suite. It reads that domain alone,
/// because a plain lookup would also return the global `AppleLanguages` that macOS keeps for every app.
public final class DefaultsLanguageStore: LanguagePreferenceStoring {
    public static let key = "AppleLanguages"

    public let domain: String
    private let defaults: UserDefaults

    /// `defaults` must write to `domain`: `.standard` with NookBar's bundle identifier, or a suite with its name.
    public init(defaults: UserDefaults, domain: String) {
        self.defaults = defaults
        self.domain = domain
    }

    public var appleLanguages: [String]? {
        get {
            defaults.persistentDomain(forName: domain)?[Self.key] as? [String]
        }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Self.key)
            } else {
                defaults.removeObject(forKey: Self.key)
            }
        }
    }
}
