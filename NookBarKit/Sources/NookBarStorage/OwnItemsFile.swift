import Foundation
import NookBarCore

/// `layout.json` through the store (DATA-01, BAR-05, BAR-06, BAR-11, R5, R6, R10): the user's spacers, groups and
/// widgets, read at launch and written at once when they change, never when nothing changed. Changes come from the
/// user's own edits in Settings, so they wait for no quiet period. A file NookBar cannot read is set aside, and NookBar
/// runs with none of them.
@MainActor
public final class OwnItemsFile: OwnItemsStoring {
    public private(set) var items = OwnItems()
    /// The copy the store made of an unreadable `layout.json` at launch.
    public private(set) var setAside: SetAsideCopy?

    private let store: DataStore
    private let reportError: (any Error) -> Void
    /// What `layout.json` holds now, or nil while it holds nothing NookBar wrote.
    private var saved: OwnItems?

    public init(store: DataStore, reportError: @escaping (any Error) -> Void = { _ in }) {
        self.store = store
        self.reportError = reportError
        switch store.load(.layout, as: OwnItems.self, version: OwnItems.schemaVersion) {
        case .loaded(let loaded):
            items = loaded
            saved = loaded
        case .setAside(let copy):
            setAside = copy
        case .missing, .blocked:
            break
        }
    }

    /// Takes `items` and writes them when the file holds something else; a failed write is reported and tried again with
    /// the next save.
    public func save(_ items: OwnItems) {
        self.items = items
        guard items != saved else { return }
        do {
            try store.save(items, to: .layout, version: OwnItems.schemaVersion)
            saved = items
        } catch {
            reportError(error)
        }
    }
}
