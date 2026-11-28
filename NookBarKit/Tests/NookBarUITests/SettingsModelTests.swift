import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

@Suite("Settings model")
struct SettingsModelTests {
    private func model(_ store: FakeSettingsStore, language: FakeLanguageStore = FakeLanguageStore()) -> SettingsModel {
        SettingsModel(
            store: store,
            language: LanguageModel(store: language, restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(),
            permissions: .fake(store: store),
            loginItem: .fake(),
            menuBar: .fake()
        )
    }

    @Test("the sidebar lists General, Menu Bar, Permissions and About, and a first open shows General")
    func firstOpen() {
        let model = model(FakeSettingsStore())
        model.open(at: nil)
        #expect(model.sections == [.general, .menuBar, .permissions, .about])
        #expect(model.selection == .general)
        #expect(model.workspaces == [.studio, .system])
        #expect(model.workspace == .system)
        #expect(model.sections(in: .studio) == [.menuBar])
        #expect(model.sections(in: .system) == [.general, .permissions, .about])
    }

    @Test(
        "SPEC-NOOKBAR-2026-11-26-001 R2.a, R2.b: workspace navigation filters missing optional controllers and preserves selection on repeat click"
    )
    func workspaceFilteringAndIdempotentSwitch() {
        let store = FakeSettingsStore()
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(),
            shortcuts: ShortcutsController(settings: store, registrar: FakeHotkeys()))

        // Neither Appearance nor Profiles is wired, so .look is omitted; Rules is nil but Shortcuts exists, so .automation stays.
        #expect(model.workspaces == [.studio, .automation, .system])
        #expect(model.sections(in: .look).isEmpty)
        #expect(model.sections(in: .automation) == [.shortcuts])

        model.open(at: .menuBar)
        #expect(model.workspace == .studio)
        #expect(model.selection == .menuBar)

        // Switching to .automation jumps to its first available section (.shortcuts) and persists it.
        model.selectWorkspace(.automation)
        #expect(model.workspace == .automation)
        #expect(model.selection == .shortcuts)
        #expect(store.settings.settingsWindow.section == .shortcuts)

        // Selecting .system -> .permissions, then clicking .system again keeps .permissions instead of resetting to .general.
        model.open(at: .permissions)
        #expect(model.workspace == .system)
        #expect(model.selection == .permissions)
        model.selectWorkspace(.system)
        #expect(model.selection == .permissions)
    }

    @Test("with the secondary bar and its items, the sidebar adds Secondary Bar and Widgets in SETT-01's order (R7)")
    func secondaryBarSections() {
        let store = FakeSettingsStore()
        let rig = SecondaryBarControllerTests.Rig()
        let own = OwnItemsController(
            store: FakeOwnItemsStore(), makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(),
            secondaryBar: rig.controller, ownItems: own)
        #expect(model.sections == [.general, .menuBar, .secondaryBar, .widgets, .permissions, .about])
        model.open(at: .widgets)
        #expect(model.selection == .widgets)
    }

    @Test("with profiles the sidebar adds Profiles after Secondary Bar, in SETT-01's order (R1 of slice 8)")
    func profilesSection() {
        let store = FakeSettingsStore()
        let rig = SecondaryBarControllerTests.Rig()
        let own = OwnItemsController(
            store: FakeOwnItemsStore(), makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let layout = LayoutRig()
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(),
            layout: layout.controller, secondaryBar: rig.controller, ownItems: own,
            shortcuts: ShortcutsController(settings: store, registrar: FakeHotkeys()),
            profiles: ProfilesController(layout: layout.controller, settings: store, files: FakeProfileFiles()))
        #expect(
            model.sections == [
                .general, .menuBar, .secondaryBar, .profiles, .shortcuts, .widgets, .permissions, .about,
            ])
        model.open(at: .profiles)
        #expect(model.selection == .profiles)
    }

    @Test("Settings tells once per opening of its window that Menu Bar shows (R2.a, R2.b of SPEC-FURL-2026-11-19-001)")
    func menuBarShownTold() {
        let model = model(FakeSettingsStore())
        var told = 0
        model.onMenuBarShown = { told += 1 }
        model.windowVisibilityChanged(true)
        model.select(.menuBar)
        #expect(told == 1)
        model.select(.menuBar)
        model.select(.general)
        model.open(at: .menuBar)
        #expect(told == 1)
        // Covered, as by another app's window, then uncovered: the same opening.
        model.windowVisibilityChanged(false)
        model.windowVisibilityChanged(true)
        #expect(told == 1)
        model.windowClosed()
        model.windowVisibilityChanged(true)
        #expect(told == 2)
    }

    @Test("Settings never tells for another section, or while its window is hidden (R2.c)", .tags(.negative))
    func menuBarShownNotTold() {
        let model = model(FakeSettingsStore())
        var told = 0
        model.onMenuBarShown = { told += 1 }
        model.select(.menuBar)
        model.select(.permissions)
        model.windowVisibilityChanged(true)
        model.select(.about)
        model.windowVisibilityChanged(false)
        model.select(.menuBar)
        #expect(told == 0)
    }

    @Test("with rules the sidebar adds Rules after Secondary Bar, before Profiles, in SETT-01's order (R1 of slice 9)")
    func rulesSection() {
        let store = FakeSettingsStore()
        let rig = SecondaryBarControllerTests.Rig()
        let own = OwnItemsController(
            store: FakeOwnItemsStore(), makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let layout = LayoutRig()
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(),
            layout: layout.controller, secondaryBar: rig.controller, ownItems: own,
            shortcuts: ShortcutsController(settings: store, registrar: FakeHotkeys()),
            profiles: ProfilesController(layout: layout.controller, settings: store, files: FakeProfileFiles()),
            rules: RulesRig().controller)
        #expect(
            model.sections == [
                .general, .menuBar, .secondaryBar, .rules, .profiles, .shortcuts, .widgets, .permissions, .about,
            ])
        model.open(at: .rules)
        #expect(model.selection == .rules)
    }

    @Test("with the style the sidebar adds Appearance after Profiles, before Shortcuts, in SETT-01's order (R8)")
    func appearanceSection() throws {
        let store = FakeSettingsStore()
        let rig = SecondaryBarControllerTests.Rig()
        let own = OwnItemsController(
            store: FakeOwnItemsStore(), makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let layout = LayoutRig()
        let style = StyleRig()
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(),
            layout: layout.controller, secondaryBar: rig.controller, ownItems: own,
            shortcuts: ShortcutsController(settings: store, registrar: FakeHotkeys()),
            profiles: ProfilesController(layout: layout.controller, settings: store, files: FakeProfileFiles()),
            rules: RulesRig().controller, style: style.controller, spacing: SpacingModel(store: MemorySpacingStore()))
        // R4 of slice 13: Advanced after Widgets, before Permissions.
        #expect(
            model.sections == [
                .general, .menuBar, .secondaryBar, .rules, .profiles, .appearance, .shortcuts, .widgets, .advanced,
                .permissions, .about,
            ])
        model.open(at: .appearance)
        #expect(model.selection == .appearance)
    }

    @Test("R7.g: Reset All Settings resets the style, the displays' own styles included, and closes the overlays")
    func resetTheStyle() throws {
        var settings = StyleFixture.settings()
        settings.appearance.perDisplay = true
        settings.appearance.set(StyleFixture.solid, for: StyleFixture.builtInKey, name: "Built-in Retina Display")
        let style = StyleRig(settings)
        style.controller.start()
        try #require(style.overlays.count == 2)
        let model = SettingsModel(
            store: style.store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: style.store), loginItem: .fake(), menuBar: .fake(),
            style: style.controller)
        model.confirmReset()
        #expect(style.store.settings.appearance == StyleSettings())
        #expect(style.overlays.allSatisfy { $0.closed })
    }

    @Test("R2.e of slice 14: Reset All Settings turns Check Icon Changes off in Settings › Rules too")
    func resetTurnsIconChecksOff() {
        var settings = NookBarSettings.defaults
        settings.rules.checkIconChanges = true
        let store = FakeSettingsStore(settings)
        let rules = RulesRig()
        rules.controller.iconSource = IconCheckSource(
            isOn: { store.settings.rules.checkIconChanges }, granted: { true }, menuBarShown: { true },
            read: { nil }, menusEnd: { nil }, displays: { [] }, grays: { _ in nil })
        rules.controller.checkIconChanges = true
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(),
            rules: rules.controller)
        model.confirmReset()
        #expect(!store.settings.rules.checkIconChanges)
        #expect(!rules.controller.checkIconChanges)
    }

    @Test("Reset All Settings keeps the Focus filter's profile to return to and the mode, which are state (R10)")
    func resetKeepsProfileState() {
        var settings = NookBarSettings.defaults
        settings.profiles.focusFilterReturn = UUID()
        settings.profiles.mode = .cleanSetup
        settings.layoutUnsettled = true
        let store = FakeSettingsStore(settings)
        let model = model(store)
        model.askToReset()
        model.confirmReset()
        #expect(store.settings.profiles == settings.profiles)
        #expect(store.settings.layoutUnsettled)
    }

    @Test("without the secondary bar, a remembered Secondary Bar section opens at General", .tags(.negative))
    func secondaryBarMissing() {
        let store = FakeSettingsStore(NookBarSettings(settingsWindow: SettingsWindowState(section: .secondaryBar)))
        let model = model(store)
        #expect(!model.sections.contains(.secondaryBar))
        #expect(model.selection == .general)
    }

    @Test("the section and frame chosen last come back after a restart")
    func remembers() {
        let store = FakeSettingsStore()
        let first = model(store)
        first.select(.about)
        let frame = ScreenRect(x: 300, y: 200, width: 900, height: 600)
        first.windowChanged(to: frame)
        let restarted = model(store)
        restarted.open(at: nil)
        #expect(restarted.selection == .about)
        #expect(restarted.frame == frame)
        #expect(store.settings.settingsWindow == SettingsWindowState(section: .about, frame: frame))
    }

    @Test("a requested section opens, and one Settings does not have opens General", .tags(.negative))
    func requestedSection() {
        let model = model(FakeSettingsStore())
        model.open(at: .about)
        #expect(model.selection == .about)
        model.open(at: .permissions)
        #expect(model.selection == .permissions)
        model.open(at: .rules)
        #expect(model.selection == .general)
    }

    @Test("a frame too small to restore is not remembered", .tags(.negative))
    func smallFrame() {
        let store = FakeSettingsStore()
        model(store).windowChanged(to: ScreenRect(x: 0, y: 0, width: 200, height: 100))
        #expect(store.settings.settingsWindow.frame == nil)
    }

    @Test("Reset All Settings asks first, Cancel changes nothing, and Reset restores defaults but keeps the language")
    func reset() {
        let store = FakeSettingsStore(
            NookBarSettings(
                settingsWindow: SettingsWindowState(
                    section: .about, frame: ScreenRect(x: 0, y: 0, width: 800, height: 500))))
        let language = FakeLanguageStore(["vi"])
        let model = model(store, language: language)
        var resets = 0
        model.onReset = { resets += 1 }
        model.askToReset()
        #expect(model.isAskingToReset)
        let updates = store.updates
        model.cancelReset()
        #expect(!model.isAskingToReset)
        #expect(store.updates == updates)
        #expect(store.settings.settingsWindow.section == .about)
        model.askToReset()
        model.confirmReset()
        #expect(store.settings == .defaults)
        #expect(model.selection == .general)
        #expect(language.appleLanguages == ["vi"])
        #expect(resets == 1)
    }

    @Test(
        "Reset All Settings puts the zone for new items back to Hidden, keeps the unsettled layout, and the arrangement shows it"
    )
    func resetTheArrangement() {
        var settings = NookBarSettings.defaults
        settings.menuBar.newItemZone = .visible
        settings.layoutUnsettled = true
        let rig = LayoutRig(settings: settings)
        let changes = ChangeCount()
        withObservationTracking {
            _ = rig.controller.newItemZone
        } onChange: {
            changes.count += 1
        }
        let model = SettingsModel(
            store: rig.settings,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: rig.settings), loginItem: .fake(), menuBar: .fake(),
            layout: rig.controller)
        model.confirmReset()
        #expect(rig.controller.newItemZone == .hidden)
        #expect(rig.settings.settings.layoutUnsettled)
        #expect(changes.count == 1)
    }

}

@Suite("Settings › About")
struct AboutModelTests {
    @Test("Copy Diagnostics puts the summary on the pasteboard and says Copied")
    func copiesDiagnostics() {
        let copier = FakeCopier()
        let about = AboutModel.fake(copier: copier)
        about.copyDiagnostics()
        #expect(copier.copied == ["NookBar 0.1 (7)"])
        #expect(about.copied)
    }

    @Test("Open Data Folder opens it, or shows the error's domain and code when it cannot")
    func opensTheDataFolder() {
        let folder = FakeDataFolder()
        let about = AboutModel.fake(dataFolder: folder)
        about.openDataFolder()
        #expect(folder.opened == 1)
        #expect(about.problem == nil)
        folder.failure = CocoaError(.fileWriteNoPermission)
        about.openDataFolder()
        #expect(about.problem?.contains("NSCocoaErrorDomain 513") == true)
    }

    @Test("Reveal shows only while a set-aside copy exists", .tags(.negative))
    func reveal() {
        let folder = FakeDataFolder()
        let about = AboutModel.fake(dataFolder: folder)
        about.refresh()
        #expect(about.revealable == nil)
        folder.newestSetAside = "settings.unreadable-20261107-101500.json"
        about.refresh()
        #expect(about.revealable == "settings.unreadable-20261107-101500.json")
        about.revealSetAside()
        #expect(folder.revealed == 1)
    }

    @Test("Export Logs… writes to the chosen file, and a cancelled panel writes nothing", .tags(.negative))
    func exportsLogs() {
        let logs = FakeLogs()
        let about = AboutModel.fake(logs: logs)
        about.exportLogs(to: nil)
        #expect(logs.exports.isEmpty)
        let file = URL(fileURLWithPath: "/tmp/nookbar.log")
        about.exportLogs(to: file)
        #expect(logs.exports == [file])
        #expect(about.exported == 12)
    }

    @Test("a data file set aside at launch is named once in About")
    func setAsideNotice() {
        let notice = SetAsideNotice(file: "settings.json", copy: "settings.unreadable-20261107-101500.json")
        let about = AboutModel.fake(setAside: notice)
        #expect(about.setAside == notice)
        #expect(
            about.setAsideMessage
                == "settings.json could not be read; kept as settings.unreadable-20261107-101500.json")
    }
}

@Suite("Settings window placement")
struct SettingsWindowPlacementTests {
    private let main = ScreenRect(x: 0, y: 0, width: 2560, height: 1410)
    private let builtIn = ScreenRect(x: 2560, y: 0, width: 1512, height: 950)

    @Test("a remembered frame on an attached display comes back as it was")
    func onScreen() {
        let frame = ScreenRect(x: 2700, y: 100, width: 700, height: 500)
        #expect(SettingsWindowPlacement.frame(saved: frame, screens: [main, builtIn], main: main) == frame)
    }

    @Test("a frame on a display that is gone opens centered on the main display at its size", .tags(.negative))
    func offScreen() {
        let frame = ScreenRect(x: 5000, y: 100, width: 700, height: 500)
        #expect(
            SettingsWindowPlacement.frame(saved: frame, screens: [main], main: main)
                == ScreenRect(x: 930, y: 455, width: 700, height: 500))
        #expect(SettingsWindowPlacement.frame(saved: nil, screens: [main], main: main) == nil)
    }
}

/// How many times an observation fired; its closure may run on any thread.
nonisolated final class ChangeCount: @unchecked Sendable {
    var count = 0
}
