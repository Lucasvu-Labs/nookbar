#if DEBUG
    import AppKit
    import NookBarCore
    import NookBarUI

    /// `make snapshots` (Debug builds only): started with `-NookBarSnapshots <folder>`, NookBar draws its Settings window
    /// there: General and About in light and dark, the reset and restart questions, the restart note and About naming
    /// a set-aside data file, each as a PNG with its text. It writes its menus' items as text and quits. It adds no
    /// status item, skips the single-copy check, opens no data folder and writes none of NookBar's defaults: its
    /// settings and language stores are in memory, and About's adapters do nothing.
    enum NookBarSnapshots {
        static let folder = UserDefaults.standard.string(forKey: "NookBarSnapshots")

        static func run(in path: String) async {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            var failed: [String] = []
            func write(_ data: Data?, as name: String) {
                do {
                    try (data ?? Data()).write(to: folder.appending(path: name))
                    if data == nil { failed.append(name) } else { print("snapshot \(name)") }
                } catch {
                    failed.append(name)
                }
            }
            func write(_ picture: Snapshots.Picture, as name: String) {
                write(picture.png, as: name + ".png")
                write(Data(picture.text.utf8), as: name + ".txt")
            }

            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Snapshots.capture = { await SnapshotCapture.png(of: $0) }
            let shown = Bundle.main.preferredLocalizations.first ?? "en"
            let language = LanguageModel(
                store: MemoryLanguageStore([shown]),
                restarter: NoRestart(),
                shipped: Bundle.main.localizations.filter { $0 != "Base" }
            )
            let model = SettingsModel(store: MemorySettingsStore(), language: language, about: about())
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .aqua),
                as: "settings-general-light")
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .darkAqua),
                as: "settings-general-dark")
            write(
                await Snapshots.settingsWindow(model: model, section: .about, appearance: .aqua),
                as: "settings-about-light")
            write(
                await Snapshots.settingsWindow(model: model, section: .about, appearance: .darkAqua),
                as: "settings-about-dark")
            write(await Snapshots.resetQuestion(model: model), as: "settings-reset-question")
            write(await Snapshots.restartQuestion(model: model, choosing: .system), as: "settings-restart-question")
            language.restartLater()
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .aqua),
                as: "settings-general-restart")
            let notice = SettingsModel(
                store: MemorySettingsStore(),
                language: language,
                about: about(
                    setAside: SetAsideNotice(file: "settings.json", copy: "settings.unreadable-20261107-101500.json"))
            )
            write(
                await Snapshots.settingsWindow(model: notice, section: .about, appearance: .aqua),
                as: "settings-about-notice")
            write(
                Data(Snapshots.describe(StatusItemController.makeMenu(openSettings: {}, quit: {})).utf8),
                as: "status-menu.txt")
            write(Data(Snapshots.describe(MainMenu.make(openSettings: {})).utf8), as: "main-menu.txt")
            if !failed.isEmpty {
                print("snapshots failed: \(failed.joined(separator: ", "))")
            }
            exit(failed.isEmpty ? 0 : 1)
        }
    }

    /// About with nothing behind it: no pasteboard, no data folder, no log.
    @MainActor
    private func about(setAside: SetAsideNotice? = nil) -> AboutModel {
        AboutModel(
            version: "0.1 (1)",
            setAside: setAside,
            diagnostics: { "" },
            copier: NoCopy(),
            dataFolder: NoDataFolder(newestSetAside: setAside?.copy),
            logs: NoLogs()
        )
    }

    private final class MemorySettingsStore: SettingsStoring {
        var settings = NookBarSettings.defaults

        func update(_ settings: NookBarSettings) {
            self.settings = settings
        }

        func flush() {}
    }

    private struct NoCopy: TextCopying {
        func copy(_ text: String) {}
    }

    private struct NoDataFolder: DataFolderShowing {
        let newestSetAside: String?

        func open() throws {}
        func revealNewestSetAside() {}
    }

    private struct NoLogs: LogExporting {
        func exportLastHour(to url: URL) throws -> Int { 0 }
    }

    private final class MemoryLanguageStore: LanguagePreferenceStoring {
        var appleLanguages: [String]?

        init(_ appleLanguages: [String]?) {
            self.appleLanguages = appleLanguages
        }
    }

    private struct NoRestart: AppRestarting {
        func restart() {}
    }
#endif
