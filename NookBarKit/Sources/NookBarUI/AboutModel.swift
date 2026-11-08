import Foundation
import NookBarCore
import Observation

/// Settings › About: the version, Copy Diagnostics, the data folder and Export Logs… (DIAG-01, DIAG-02, DIAG-06).
@Observable
public final class AboutModel {
    /// Such as `0.1 (7)`.
    public let version: String
    /// The set-aside copy of a data file NookBar could not read at this launch, mentioned once (DATA-03).
    public let setAside: SetAsideNotice?
    /// Copy Diagnostics was pressed in the last two seconds.
    public private(set) var copied = false
    /// The newest set-aside copy, for Reveal; nil hides the button (DIAG-02).
    public private(set) var revealable: String?
    /// What went wrong with the last action, by error domain and code.
    public private(set) var problem: String?
    /// How many entries the last Export Logs… wrote.
    public private(set) var exported: Int?

    /// Opens the welcome window; the composition root sets it (ONB-03).
    @ObservationIgnored public var onShowWelcome: (() -> Void)?

    @ObservationIgnored private let diagnostics: () -> String
    @ObservationIgnored private let copier: any TextCopying
    @ObservationIgnored private let dataFolder: any DataFolderShowing
    @ObservationIgnored private let logs: any LogExporting
    /// How long Copied shows.
    @ObservationIgnored private let copiedFor: Duration

    public init(
        version: String,
        setAside: SetAsideNotice?,
        diagnostics: @escaping () -> String,
        copier: any TextCopying,
        dataFolder: any DataFolderShowing,
        logs: any LogExporting,
        copiedFor: Duration = .seconds(2)
    ) {
        self.copiedFor = copiedFor
        self.version = version
        self.setAside = setAside
        self.diagnostics = diagnostics
        self.copier = copier
        self.dataFolder = dataFolder
        self.logs = logs
    }

    /// Settings' one mention of a data file set aside at this launch (DATA-03).
    public var setAsideMessage: String? {
        setAside.map { String(localized: "\($0.file) could not be read; kept as \($0.copy)", bundle: .module) }
    }

    public func copyDiagnostics() {
        copier.copy(diagnostics())
        copied = true
        let copiedFor = copiedFor
        Task { [weak self] in
            try? await Task.sleep(for: copiedFor)
            // A task closure that captures `self` weakly can come back from an await off the main actor (slice 3, T7).
            await MainActor.run { self?.copied = false }
        }
    }

    public func openDataFolder() {
        do {
            try dataFolder.open()
            problem = nil
        } catch {
            problem = String(localized: "Could not open the data folder (\(Self.code(of: error))).", bundle: .module)
        }
        refresh()
    }

    /// Show Welcome (ONB-03).
    public func showWelcome() {
        onShowWelcome?()
    }

    public func revealSetAside() {
        dataFolder.revealNewestSetAside()
    }

    /// Writes the log to the file the save panel chose, or nothing when it was cancelled.
    public func exportLogs(to url: URL?) {
        guard let url else { return }
        do {
            exported = try logs.exportLastHour(to: url)
            problem = nil
        } catch {
            problem = String(localized: "Could not export the logs (\(Self.code(of: error))).", bundle: .module)
        }
    }

    /// Reads again which set-aside copy Reveal shows, as Settings appears.
    public func refresh() {
        revealable = dataFolder.newestSetAside
    }

    /// An error by domain and code, which name no file or folder.
    private static func code(of error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }
}

/// A data file NookBar set aside at this launch, as Settings mentions it.
public struct SetAsideNotice: Equatable, Sendable {
    /// Such as `settings.json`.
    public let file: String
    /// Such as `settings.unreadable-20261107-101500.json`.
    public let copy: String

    public init(file: String, copy: String) {
        self.file = file
        self.copy = copy
    }
}
