import Foundation
import NookBarCore
import Observation

/// Settings › General › Language (ADR-WS-2026-10-22-004).
@Observable
public final class LanguageModel {
    public let options: [InterfaceLanguage]
    public private(set) var selection: InterfaceLanguage
    /// The "restart now?" question is showing.
    public var isAskingToRestart = false
    /// A new language was chosen and NookBar has not restarted since.
    public private(set) var restartIsPending = false

    @ObservationIgnored private let store: any LanguagePreferenceStoring
    @ObservationIgnored private let restarter: any AppRestarting

    public init(store: any LanguagePreferenceStoring, restarter: any AppRestarting, shipped: [String]) {
        self.store = store
        self.restarter = restarter
        options = InterfaceLanguage.options(shipped: shipped)
        selection = InterfaceLanguage.current(appleLanguages: store.appleLanguages, shipped: shipped)
    }

    /// Stores the choice and asks whether to restart now.
    public func choose(_ language: InterfaceLanguage) {
        guard language != selection else { return }
        selection = language
        store.appleLanguages = language.appleLanguages
        isAskingToRestart = true
    }

    public func restartNow() {
        isAskingToRestart = false
        restarter.restart()
    }

    /// Settings then says that the language changes at the next start, and offers Restart Now.
    public func restartLater() {
        isAskingToRestart = false
        restartIsPending = true
    }

    /// What the picker shows for a choice.
    public func name(of language: InterfaceLanguage) -> String {
        switch language {
        case .system: String(localized: "Same as macOS", bundle: .module)
        case .language(let code): InterfaceLanguage.nativeName(of: code)
        }
    }
}
