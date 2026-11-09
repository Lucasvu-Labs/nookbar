import Foundation
import NookBarCore

/// `rules.json` through the store (RULE-18, R1 of slice 9): read at launch, written at once when the user's rules change,
/// never when nothing changed, and never while there are none and no file. A file NookBar cannot read is set aside, and
/// NookBar starts with no rule, so nothing runs from it (R1.b).
@MainActor
public final class RulesFile: RulesStoring {
    public private(set) var rules = RuleSet()
    public private(set) var setAsideName: String?

    private let store: DataStore
    private let reportError: (any Error) -> Void
    /// What `rules.json` holds now; empty while there is no file.
    private var saved = RuleSet()

    public init(store: DataStore, reportError: @escaping (any Error) -> Void = { _ in }) {
        self.store = store
        self.reportError = reportError
        switch store.load(.rules, as: RuleSet.self, version: RuleSet.schemaVersion) {
        case .loaded(let loaded):
            rules = loaded
            saved = loaded
        case .setAside(let copy):
            setAsideName = copy.name
        case .missing, .blocked:
            break
        }
    }

    public func save(_ rules: RuleSet) {
        self.rules = rules
        guard rules != saved else { return }
        do {
            try store.save(rules, to: .rules, version: RuleSet.schemaVersion)
            saved = rules
        } catch {
            reportError(error)
        }
    }
}

/// `rule-log.json` through the store (RULE-10, R8 of slice 9): a change is written once `quietPeriod` passes without
/// another, and at once on quit; never when nothing changed, so a NookBar without rules never makes the file. A file
/// NookBar cannot read is set aside, and the log starts empty.
@MainActor
public final class RuleLogFile: RuleLogStoring {
    public static let quietPeriod: Duration = .milliseconds(300)

    public private(set) var log = RuleLog()

    private let store: DataStore
    private let quietPeriod: Duration
    private let reportError: (any Error) -> Void
    private var saved = RuleLog()
    private var pending: Task<Void, Never>?

    public init(
        store: DataStore, quietPeriod: Duration = RuleLogFile.quietPeriod,
        reportError: @escaping (any Error) -> Void = { _ in }
    ) {
        self.store = store
        self.quietPeriod = quietPeriod
        self.reportError = reportError
        if case .loaded(let loaded) = store.load(.ruleLog, as: RuleLog.self, version: RuleLog.schemaVersion) {
            log = loaded
            saved = loaded
        }
    }

    public func update(_ log: RuleLog) {
        self.log = log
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
        guard log != saved else { return }
        do {
            try store.save(log, to: .ruleLog, version: RuleLog.schemaVersion)
            saved = log
        } catch {
            reportError(error)
        }
    }
}
