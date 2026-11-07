import Foundation
import NookBarCore

@testable import NookBarUI

final class FakeLanguageStore: LanguagePreferenceStoring {
    var appleLanguages: [String]?

    init(_ appleLanguages: [String]? = nil) {
        self.appleLanguages = appleLanguages
    }
}

final class FakeRestarter: AppRestarting {
    var restarts = 0

    func restart() {
        restarts += 1
    }
}

final class FakeSettingsStore: SettingsStoring {
    var settings: NookBarSettings
    var updates = 0

    init(_ settings: NookBarSettings = .defaults) {
        self.settings = settings
    }

    func update(_ settings: NookBarSettings) {
        self.settings = settings
        updates += 1
    }

    func flush() {}
}

final class FakeCopier: TextCopying {
    var copied: [String] = []

    func copy(_ text: String) {
        copied.append(text)
    }
}

final class FakeDataFolder: DataFolderShowing {
    var opened = 0
    var revealed = 0
    var newestSetAside: String?
    var failure: (any Error)?

    func open() throws {
        if let failure { throw failure }
        opened += 1
    }

    func revealNewestSetAside() {
        revealed += 1
    }
}

final class FakeLogs: LogExporting, @unchecked Sendable {
    var exports: [URL] = []

    func exportLastHour(to url: URL) throws -> Int {
        exports.append(url)
        return 12
    }
}

extension AboutModel {
    static func fake(
        setAside: SetAsideNotice? = nil,
        copier: FakeCopier = FakeCopier(),
        dataFolder: FakeDataFolder = FakeDataFolder(),
        logs: FakeLogs = FakeLogs()
    ) -> AboutModel {
        AboutModel(
            version: "0.1 (7)", setAside: setAside, diagnostics: { "NookBar 0.1 (7)" }, copier: copier,
            dataFolder: dataFolder, logs: logs)
    }
}
