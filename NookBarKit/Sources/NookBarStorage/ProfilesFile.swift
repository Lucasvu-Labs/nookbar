import Foundation
import NookBarCore

/// `profiles.json` through the store (DATA-01, HIDE-19, PROF-01): the saved layout, read at launch and written at once
/// when it changes, never when nothing changed. Saves are rare, a reading the gate records or the user's arrangement,
/// so they wait for no quiet period. A file NookBar cannot read is set aside, and NookBar runs as if nothing were saved.
@MainActor
public final class ProfilesFile: LayoutStoring {
    public private(set) var profiles: ProfileSet?
    /// The copy the store made of an unreadable `profiles.json` at launch.
    public private(set) var setAside: SetAsideCopy?
    /// Whether NookBar read `profiles.json` at launch, or found none: false when it was set aside or blocked, so that
    /// nothing that names a profile, such as a profile's shortcut, is dropped for a file NookBar could not read (R8.e of
    /// slice 8).
    public private(set) var wasRead = true

    private let store: DataStore
    private let reportError: (any Error) -> Void
    /// What `profiles.json` holds now, or nil while it holds nothing NookBar wrote.
    private var saved: ProfileSet?

    public init(store: DataStore, reportError: @escaping (any Error) -> Void = { _ in }) {
        self.store = store
        self.reportError = reportError
        switch store.load(.profiles, as: ProfileSet.self, version: ProfileSet.schemaVersion) {
        case .loaded(let loaded):
            profiles = loaded
            saved = loaded
        case .setAside(let copy):
            setAside = copy
            wasRead = false
        case .blocked:
            wasRead = false
        case .missing:
            break
        }
    }

    /// Takes `profiles` and writes it when the file holds something else; a failed write is reported and tried again
    /// with the next save.
    public func save(_ profiles: ProfileSet) {
        self.profiles = profiles
        guard profiles != saved else { return }
        do {
            try store.save(profiles, to: .profiles, version: ProfileSet.schemaVersion)
            saved = profiles
        } catch {
            reportError(error)
        }
    }
}
