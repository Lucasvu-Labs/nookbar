import Foundation
import NookBarCore

/// `settings.json` through the store (DATA-02, SETT-03): a change is saved once `quietPeriod` passes without another,
/// never on a timer and never when nothing changed, and at once when NookBar quits.
@MainActor
public final class SettingsFile: SettingsStoring {
    public static let quietPeriod: Duration = .milliseconds(300)

    public private(set) var settings: NookBarSettings
    /// The copy the store made of an unreadable `settings.json` at launch, for Settings to mention once.
    public private(set) var setAside: SetAsideCopy?

    private let store: DataStore
    private let quietPeriod: Duration
    private let reportError: (any Error) -> Void
    /// What `settings.json` holds now, or nil while it holds nothing NookBar wrote.
    private var saved: NookBarSettings?
    private var pending: Task<Void, Never>?

    public init(
        store: DataStore,
        quietPeriod: Duration = SettingsFile.quietPeriod,
        reportError: @escaping (any Error) -> Void = { _ in }
    ) {
        self.store = store
        self.quietPeriod = quietPeriod
        self.reportError = reportError
        var rewrite = false
        switch store.load(.settings, as: NookBarSettings.self, version: NookBarSettings.schemaVersion) {
        case .loaded(let loaded):
            settings = loaded
            // A hand-edited value read as its default, or a field a newer slice added: write what NookBar would.
            if store.holds(loaded, in: .settings, version: NookBarSettings.schemaVersion) {
                saved = loaded
            } else {
                rewrite = true
            }
        case .setAside(let copy):
            settings = .defaults
            setAside = copy
            saved = .defaults
        case .missing, .blocked:
            // No file means the defaults: a change back to them writes nothing.
            settings = .defaults
            saved = .defaults
        }
        if rewrite {
            saveIfChanged()
        }
    }

    public func update(_ settings: NookBarSettings) {
        self.settings = settings
        pending?.cancel()
        pending = Task { [quietPeriod] in
            try? await Task.sleep(for: quietPeriod)
            guard !Task.isCancelled else { return }
            self.saveIfChanged()
        }
    }

    public func flush() {
        pending?.cancel()
        pending = nil
        saveIfChanged()
    }

    private func saveIfChanged() {
        guard settings != saved else { return }
        do {
            try store.save(settings, to: .settings, version: NookBarSettings.schemaVersion)
            saved = settings
        } catch {
            reportError(error)
        }
    }
}
