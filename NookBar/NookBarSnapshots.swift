#if DEBUG
    import AppKit
    import NookBarCore
    import NookBarUI

    /// `make snapshots` (Debug builds only): started with `-NookBarSnapshots <folder>`, NookBar draws its Settings window
    /// there in light and dark, asking to restart and with the restart note, each as a PNG with its text, writes its
    /// menus' items as text, and quits. It adds no status item, skips the single-copy check and writes none of
    /// NookBar's defaults: its language store is in memory.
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
            let shown = Bundle.main.preferredLocalizations.first ?? "en"
            let model = LanguageModel(
                store: MemoryLanguageStore([shown]),
                restarter: NoRestart(),
                shipped: Bundle.main.localizations.filter { $0 != "Base" }
            )
            write(await Snapshots.settingsWindow(language: model, appearance: .aqua), as: "settings-general-light")
            write(await Snapshots.settingsWindow(language: model, appearance: .darkAqua), as: "settings-general-dark")
            write(await Snapshots.restartQuestion(language: model, choosing: .system), as: "settings-restart-question")
            model.restartLater()
            write(await Snapshots.settingsWindow(language: model, appearance: .aqua), as: "settings-general-restart")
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
