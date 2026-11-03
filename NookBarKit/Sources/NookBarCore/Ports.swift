/// NookBar's own `AppleLanguages` preference: the key in its own defaults domain, never the global one.
public protocol LanguagePreferenceStoring: AnyObject {
    var appleLanguages: [String]? { get set }
}

/// Restarts NookBar so that a new interface language takes effect.
@MainActor
public protocol AppRestarting {
    func restart()
}

/// Asks the NookBarScanner service for its version.
public protocol ScannerConnecting: Sendable {
    func version() async throws -> String
}
