import Foundation
import NookBarCore
import Synchronization
import Testing

@testable import NookBarUI

private nonisolated final class MemoryBackupFiles: ProfileFileAccessing, @unchecked Sendable {
    var files: [URL: Data] = [:]
    var throwTooLarge = false

    func read(_ url: URL, limit: Int) throws -> Data {
        if throwTooLarge {
            throw ProfileImportError.tooLarge
        }
        guard let data = files[url] else {
            throw CocoaError(.fileNoSuchFile)
        }
        guard data.count <= limit else {
            throw ProfileImportError.tooLarge
        }
        return data
    }

    func write(_ data: Data, to url: URL) throws {
        files[url] = data
    }
}

@MainActor
@Suite("Backup model")
struct BackupModelTests {
    @Test(
        "SPEC-003 R5.a: export and import restore live controllers, strip approvals, and preserve target PermissionHistory and WelcomeState"
    )
    func exportAndImportSyncsControllersAndPreservesPermissions() async throws {
        let files = MemoryBackupFiles()
        let url = URL(fileURLWithPath: "/tmp/nookbar-test-backup.json")

        // Source setup with custom appearance, profile, ownItems, and approved shell rule.
        var sourceSettings = NookBarSettings.defaults
        sourceSettings.appearance = StyleSettings(
            shared: MenuBarStyle(fill: .solid(.black), cornerRadius: 12), layoutMode: .splitBar)
        let p1 = Profile(
            id: UUID(), name: "Studio", symbol: "display",
            arrangement: Arrangement(visible: [BarFixture.key("a")], hidden: [BarFixture.key("h1")]))
        let sourceProfiles = ProfileSet(profiles: [p1], activeProfile: p1.id)
        let sourceOwn = OwnItems(
            spacers: [Spacer(width: 32, style: .line)],
            groups: [ItemGroup(name: "Dev", symbol: "cpu", showsName: true)])
        let shellID = UUID()
        let approvedShell = Rule(
            id: shellID, name: "Check",
            trigger: .shellCommand(
                ShellCheck(
                    command: "true", intervalSeconds: 60,
                    approval: FakeApprovals.approval(of: "true"))),
            action: .showZone(.hidden, seconds: 10))
        let exported = try NookBarBackup.export(
            BackupSnapshot(
                settings: sourceSettings, profiles: sourceProfiles, ownItems: sourceOwn,
                rules: RuleSet(rules: [approvedShell])))
        try files.write(exported, to: url)

        // Target machine has its own PermissionHistory and WelcomeState + existing stale state.
        var targetInitial = NookBarSettings.defaults
        targetInitial.permissions.accessibility = PermissionRecord(asked: true, seenGranted: true)
        targetInitial.welcome.done = true
        let settingsStore = FakeSettingsStore(targetInitial)
        let layoutRig = LayoutRig(profiles: ProfileSet(profiles: [Profile(name: "Old")]))
        let ownItemsStore = FakeOwnItemsStore()
        let ownItems = OwnItemsController(
            store: ownItemsStore, makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let rulesRig = RulesRig([RulesRig.rule(99, .wifiDisconnected)])
        await rulesRig.controller.start(granted: [])

        var reloaded = 0
        let model = BackupModel(
            files: files, settingsStore: settingsStore, ownItems: ownItems, layout: layoutRig.controller,
            rules: rulesRig.controller, reloadSettings: { reloaded += 1 })

        await model.importBackup(from: url)
        #expect(model.message == BackupMessage.imported)
        #expect(reloaded == 1)
        // Target appearance restored while PermissionHistory & WelcomeState preserved!
        #expect(settingsStore.settings.appearance == sourceSettings.appearance)
        #expect(settingsStore.settings.permissions.accessibility == PermissionRecord(asked: true, seenGranted: true))
        #expect(settingsStore.settings.welcome.done)
        // Live controllers updated synchronously!
        #expect(ownItems.items == sourceOwn)
        #expect(layoutRig.controller.profiles?.profiles.map { $0.name } == ["Studio"])
        #expect(rulesRig.controller.rules.map(\.id) == [shellID])
        #expect(rulesRig.controller.approved[shellID] == false)
    }

    @Test(
        "SPEC-003 R5.c: ProfileImportError.tooLarge maps to BackupImportError.tooLarge and invalid backup leaves stores untouched",
        .tags(.negative))
    func invalidBackupMapsTooLargeAndLeavesStateUntouched() async {
        let files = MemoryBackupFiles()
        files.throwTooLarge = true
        let url = URL(fileURLWithPath: "/tmp/oversized.json")

        let settingsStore = FakeSettingsStore()
        let existingProfile = Profile(name: "KeepMe")
        let layoutRig = LayoutRig(profiles: ProfileSet(profiles: [existingProfile], activeProfile: existingProfile.id))
        let ownItems = OwnItemsController(
            store: FakeOwnItemsStore(), makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let rulesRig = RulesRig([RulesRig.rule(1, .wifiDisconnected)])
        let model = BackupModel(
            files: files, settingsStore: settingsStore, ownItems: ownItems, layout: layoutRig.controller,
            rules: rulesRig.controller)

        await model.importBackup(from: url)
        #expect(model.message == BackupMessage.importFailed(.tooLarge))
        #expect(layoutRig.controller.profiles?.profiles.map { $0.name } == ["KeepMe"])
        #expect(rulesRig.controller.rules.count == 1)
    }

    @Test(
        "importBackup preserves backup appearance over activeProfile.appearance, marks unsettled when cannot drag, and clears removed own-item positions"
    )
    func importOrderUnsettledAndOwnItemCleanup() async throws {
        let files = MemoryBackupFiles()
        let url = URL(fileURLWithPath: "/tmp/nookbar-order-backup.json")

        var sourceSettings = NookBarSettings.defaults
        sourceSettings.appearance = StyleSettings(
            shared: StylePreset.warmSunset.style, perDisplay: true, layoutMode: .fullBar)
        let profileWithDifferentLook = Profile(
            id: UUID(), name: "Work", symbol: "briefcase",
            arrangement: Arrangement(visible: [BarFixture.key("a")], hidden: [BarFixture.key("h1")]),
            appearance: ProfileAppearance(style: StylePreset.obsidianSplit.style, layoutMode: .splitBar))
        let exported = try NookBarBackup.export(
            BackupSnapshot(
                settings: sourceSettings,
                profiles: ProfileSet(profiles: [profileWithDifferentLook], activeProfile: profileWithDifferentLook.id),
                ownItems: OwnItems(),
                rules: RuleSet(rules: [])))
        try files.write(exported, to: url)

        let styleRig = StyleRig(.defaults)
        let settingsStore = styleRig.store
        styleRig.controller.start()
        let layoutRig = LayoutRig(profiles: ProfileSet(profiles: [Profile(name: "Everyday")]))
        // Simulate fresh Mac without Accessibility yet (canDrag == false):
        layoutRig.dragger.canPost = false
        var lastActiveID = layoutRig.controller.profiles?.active?.id
        layoutRig.controller.onProfilesChanged = { next in
            let activeID = next?.active?.id
            if activeID != lastActiveID {
                lastActiveID = activeID
                if let look = next?.active?.appearance {
                    styleRig.controller.applyProfileAppearance(look)
                }
            }
        }

        let oldSpacerID = UUID()
        var createdFake: FakeOwnItem?
        let ownItems = OwnItemsController(
            store: FakeOwnItemsStore(OwnItems(spacers: [Spacer(id: oldSpacerID, width: 16)])),
            makeItem: { kind, id in
                let item = FakeOwnItem(kind, id: id)
                createdFake = item
                return item
            }, mover: FakeMover(), showEveryZone: {})
        await ownItems.start()
        let rulesRig = RulesRig([])

        let model = BackupModel(
            files: files, settingsStore: settingsStore, ownItems: ownItems, layout: layoutRig.controller,
            rules: rulesRig.controller, reloadSettings: { styleRig.controller.reloadSettings() })

        await model.importBackup(from: url)
        #expect(styleRig.controller.settings == sourceSettings.appearance)
        #expect(layoutRig.controller.isUnsettled)
        #expect(createdFake?.removed == true)

        // R2-A2: Importing checkIconChanges = true starts .icon source, and fast .restore clearing layoutUnsettled
        // before importBackup finishes is NOT overwritten back to true!
        var iconBackupSettings = NookBarSettings.defaults
        iconBackupSettings.rules.checkIconChanges = true
        let iconRule = Rule(
            id: UUID(), name: "WatchIcon",
            trigger: .iconChanged(item: BarFixture.key("a"), intervalSeconds: 30),
            action: .showZone(.hidden, seconds: 10))
        let iconData = try NookBarBackup.export(
            BackupSnapshot(
                settings: iconBackupSettings,
                profiles: ProfileSet(
                    profiles: [
                        Profile(id: UUID(), name: "Everyday", arrangement: Arrangement(visible: [BarFixture.key("a")]))
                    ]),
                ownItems: OwnItems(),
                rules: RuleSet(rules: [iconRule])))
        let iconURL = URL(fileURLWithPath: "/tmp/nookbar-icon-backup.json")
        try files.write(iconData, to: iconURL)

        var targetInitial = NookBarSettings.defaults
        targetInitial.layoutUnsettled = true
        let targetStore = FakeSettingsStore(targetInitial)
        let settleLayout = LayoutRig(
            profiles: ProfileSet(profiles: [Profile(name: "Old")]), settings: targetInitial)
        let iconRulesRig = RulesRig([])
        var observedSources: Set<RuleSource> = []
        iconRulesRig.controller.onEvent = { event in
            if case .sources(let running) = event { observedSources = Set(running) }
        }
        iconRulesRig.controller.iconSource = IconCheckSource(
            isOn: { targetStore.settings.rules.checkIconChanges }, granted: { true }, menuBarShown: { true },
            read: { nil }, menusEnd: { nil }, displays: { [] }, grays: { _ in nil })
        await iconRulesRig.controller.start(granted: [.accessibility, .screenRecording])

        // Simulate LayoutController clearing layoutUnsettled during restore while importBackup awaits rules.replaceRuleSet:
        settleLayout.controller.onProfilesChanged = { _ in
            var cleared = targetStore.settings
            cleared.layoutUnsettled = false
            targetStore.update(cleared)
        }
        let iconModel = BackupModel(
            files: files, settingsStore: targetStore, ownItems: ownItems, layout: settleLayout.controller,
            rules: iconRulesRig.controller, reloadSettings: { iconRulesRig.controller.reloadSettings() })
        await iconModel.importBackup(from: iconURL)
        #expect(iconRulesRig.controller.checkIconChanges)
        #expect(observedSources.contains(.icon))
        #expect(!targetStore.settings.layoutUnsettled)
        iconRulesRig.controller.stop()
    }
}
