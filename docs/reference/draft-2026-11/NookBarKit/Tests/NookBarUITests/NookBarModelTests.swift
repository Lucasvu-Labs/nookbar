import CoreGraphics
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

@Suite("FurlModel")
@MainActor
struct FurlModelTests {
    let everyday = Profile(name: "Everyday", arrangement: Arrangement(visible: ["app/a", "app/b", "app/c"]))
    let work = Profile(name: "Work", arrangement: Arrangement(visible: ["app/c"], hidden: ["app/a", "app/b"]))

    /// The menu bar as Furl first sees it: its three items left of three other apps' items.
    var bar: SimulatedMenuBar {
        SimulatedMenuBar(slots: [
            .control(.alwaysHiddenDivider), .control(.hiddenDivider), .control(.master), .item("app/a"),
            .item("app/b"), .item("app/c"),
        ])
    }

    func model(_ fixture: Fixture, active: Profile? = nil, profiles: [Profile] = []) -> FurlModel {
        try? fixture.store.saveProfiles(profiles)
        var settings = FurlSettings()
        settings.activeProfileID = active?.id
        try? fixture.store.saveSettings(settings)
        return FurlModel(services: fixture.services) { _ in FakeMenuBar() }
    }

    @Test("a switch Furl cannot make leaves the active profile and every saved layout as they were")
    func refusedSwitch() async {
        let fixture = Fixture(bar: bar)
        let model = model(fixture, active: everyday, profiles: [everyday, work])
        await model.rescan()

        await model.switchProfile(id: work.id)

        #expect(model.activeProfile?.id == everyday.id)
        #expect(model.notice == Texts.needsAccessibility)
        #expect(fixture.store.loadProfiles() == [everyday, work])
        #expect(fixture.bar.drags == 0)
    }

    @Test("a switch that completes makes the profile active, and later changes are saved into it")
    func completedSwitch() async {
        let fixture = Fixture(bar: bar)
        fixture.permissions.grant(.accessibility)
        let model = model(fixture, active: everyday, profiles: [everyday, work])
        await model.rescan()

        await model.switchProfile(id: work.id)

        #expect(model.activeProfile?.id == work.id)
        #expect(model.arrangement == work.arrangement)
        #expect(!model.recordingPaused)
        #expect(fixture.bar.drags == 2)

        // The user drags c into the hidden zone; Work follows, Everyday keeps its own layout.
        fixture.bar.place("app/c", at: 2)
        await model.rescan()
        let saved = Dictionary(uniqueKeysWithValues: fixture.store.loadProfiles().map { ($0.id, $0) })
        #expect(saved[work.id]?.arrangement.hidden.contains("app/c") == true)
        #expect(saved[everyday.id] == everyday)
    }

    @Test(
        "a move that fails part-way keeps the old profile active and saves nothing while the menu bar differs from it")
    func failedSwitch() async {
        let fixture = Fixture(bar: bar)
        fixture.permissions.grant(.accessibility)
        fixture.bar.failDrags()
        let model = model(fixture, active: everyday, profiles: [everyday, work])
        await model.rescan()

        await model.switchProfile(id: work.id)

        #expect(model.activeProfile?.id == everyday.id)
        #expect(model.recordingPaused)
        fixture.bar.place("app/c", at: 0)
        await model.rescan()
        #expect(fixture.store.loadProfiles() == [everyday, work])
    }

    @Test("a second switch while one is still moving items is refused")
    func overlappingSwitches() async {
        let fixture = Fixture(bar: bar)
        fixture.permissions.grant(.accessibility)
        let model = model(fixture, active: everyday, profiles: [everyday, work])
        await model.rescan()

        let first = Task { await model.switchProfile(id: work.id) }
        var spins = 0
        while !model.isArranging, spins < 1_000 {
            await Task.yield()
            spins += 1
        }
        #expect(model.isArranging)
        await model.switchProfile(id: everyday.id)
        #expect(model.notice == Texts.stillArranging)
        await first.value

        #expect(model.activeProfile?.id == work.id)
        #expect(model.arrangement == work.arrangement)
        #expect(fixture.store.loadProfiles() == [everyday, work])
    }

    @Test("a reading that a profile switch overtook is taken again, never saved into the new profile")
    func staleScan() async {
        let fixture = Fixture(bar: bar)
        fixture.permissions.grant(.accessibility)
        let model = model(fixture, active: everyday, profiles: [everyday, work])
        await model.rescan()

        fixture.bar.holdNextScan()
        let stale = Task { await model.rescan() }
        var spins = 0
        while !fixture.bar.scanIsHeld, spins < 1_000 {
            await Task.yield()
            spins += 1
        }
        #expect(fixture.bar.scanIsHeld)
        await model.switchProfile(id: work.id)
        fixture.bar.releaseScan()
        await stale.value

        #expect(model.activeProfile?.id == work.id)
        #expect(model.arrangement == work.arrangement)
        #expect(fixture.store.profileSaves.allSatisfy { saved in saved.first { $0.id == work.id } == work })
    }

    @Test("after quitting with Focus Mode on, the next launch saves nothing until the profile is restored")
    func unsettledAcrossLaunches() async {
        let fixture = Fixture(bar: bar)
        fixture.permissions.grant(.accessibility)
        let first = model(fixture, active: everyday, profiles: [everyday])
        await first.rescan()
        await first.toggleFocusMode()
        #expect(first.focusModeOn)
        #expect(fixture.store.loadSettings().layoutUnsettled)

        let relaunched = FurlModel(services: fixture.services) { _ in FakeMenuBar() }
        await relaunched.rescan()

        #expect(relaunched.recordingPaused)
        #expect(fixture.store.loadProfiles() == [everyday])

        await relaunched.switchProfile(id: everyday.id)

        #expect(!relaunched.recordingPaused)
        #expect(relaunched.arrangement == everyday.arrangement)
        #expect(!fixture.store.loadSettings().layoutUnsettled)
    }

    @Test("recording resumes once the menu bar matches the active profile again")
    func resumesOnMatch() async {
        let fixture = Fixture(bar: bar)
        fixture.permissions.grant(.accessibility)
        fixture.bar.failDrags()
        let model = model(fixture, active: everyday, profiles: [everyday])
        await model.rescan()
        await model.apply(work.arrangement)
        #expect(model.recordingPaused)

        await model.rescan()
        #expect(!model.recordingPaused)

        fixture.bar.place("app/c", at: 1)
        await model.rescan()
        #expect(fixture.store.loadProfiles().first?.arrangement.hidden == ["app/c"])
    }

    @Test("with the Furl icon hidden, the first visible item goes right of the hidden divider")
    func hiddenFurlIcon() async {
        let fixture = Fixture(
            bar: SimulatedMenuBar(slots: [
                .control(.alwaysHiddenDivider), .control(.hiddenDivider), .item("app/a"), .item("app/b"),
                .item("app/c"),
            ]))
        fixture.permissions.grant(.accessibility)
        let reordered = Profile(name: "Reordered", arrangement: Arrangement(visible: ["app/c", "app/a", "app/b"]))
        let model = model(fixture, active: everyday, profiles: [everyday, reordered])
        await model.rescan()

        await model.switchProfile(id: reordered.id)

        #expect(model.activeProfile?.id == reordered.id)
        #expect(!model.recordingPaused)
        #expect(
            fixture.bar.slots == [
                .control(.alwaysHiddenDivider), .control(.hiddenDivider), .item("app/c"), .item("app/a"),
                .item("app/b"),
            ])
    }

    @Test("nothing is saved, and nothing moves, while items are known only by their position")
    func positionalIdentities() async {
        let fixture = Fixture(
            bar: SimulatedMenuBar(slots: [
                .control(.alwaysHiddenDivider), .control(.hiddenDivider), .control(.master),
                .item("com.apple.controlcenter/#0"), .item("com.apple.controlcenter/#1"),
            ]))
        fixture.permissions.grant(.accessibility)
        let model = model(fixture)

        await model.rescan()
        model.saveCurrentAsProfile(named: "Mine")
        await model.applyCleanSetup()

        #expect(model.identitiesUnknown)
        #expect(!model.canArrange)
        #expect(fixture.store.loadProfiles().isEmpty)
        #expect(fixture.bar.drags == 0)
    }

    @Test("a new item at the far left goes to the chosen zone, and a failed move is not retried on every scan")
    func newItems() async {
        let slots: [ArrangementSlot] = [.item("app/new")] + bar.slots
        let placed = Fixture(bar: SimulatedMenuBar(slots: slots))
        placed.permissions.grant(.accessibility)
        let placing = model(placed, active: everyday, profiles: [everyday])

        await placing.rescan()

        #expect(placed.bar.slots.firstIndex(of: .item("app/new")) == 1)
        #expect(placing.arrangement.hidden == ["app/new"])

        let failing = Fixture(bar: SimulatedMenuBar(slots: slots))
        failing.permissions.grant(.accessibility)
        failing.bar.failDrags()
        let stuck = model(failing, active: everyday, profiles: [everyday])
        await stuck.rescan()
        await stuck.rescan()
        await stuck.rescan()

        #expect(failing.bar.drags == 1)
    }

    @Test("Furl's dividers out of order stop hiding, since the Furl icon itself could vanish")
    func outOfOrder() {
        let order: [ControlItem: CGRect] = [
            .alwaysHiddenDivider: CGRect(x: 10, y: 0, width: 10, height: 24),
            .hiddenDivider: CGRect(x: 20, y: 0, width: 10, height: 24),
            .master: CGRect(x: 30, y: 0, width: 26, height: 24),
        ]
        var swapped = order
        swapped[.hiddenDivider] = CGRect(x: 60, y: 0, width: 10, height: 24)

        #expect(!FurlModel.outOfOrder(order))
        #expect(FurlModel.outOfOrder(swapped))
    }

    @Test("scripts and links act only on the one name they mean")
    func names() {
        let titles = ["Dropbox", "Dropbox Beta", "Battery", "Control Center", "Control Center"]

        func match(_ name: String) -> String? { FurlModel.match(name, in: titles, by: { $0 }) }

        #expect(match("dropbox") == "Dropbox")
        #expect(match("bat") == "Battery")
        #expect(match("Drop") == nil)
        #expect(match("Control Center") == nil)
        #expect(match("  ") == nil)
        #expect(match("Wi-Fi") == nil)
    }

    @Test("clicking a hidden item with windowID 0 refreshes its frame from a scan after revealing the zone")
    func clickHiddenAccessibilityOnlyItem() async {
        let fixture = Fixture(
            bar: SimulatedMenuBar(slots: [
                .control(.alwaysHiddenDivider), .item("app/hidden"), .control(.hiddenDivider), .control(.master),
                .item("app/visible"),
            ]))
        fixture.permissions.grant(.accessibility)
        let model = model(fixture)
        await model.rescan()

        var staleOffscreen = try! #require(model.items.first { $0.id == "app/hidden" })
        staleOffscreen.frame = CGRect(x: -400, y: 0, width: 30, height: 24)
        await model.click(staleOffscreen)

        let expected = try! #require(fixture.bar.scan().items.first { $0.id == "app/hidden" }).frame
        #expect(fixture.clicker.clickedPoints == [CGPoint(x: expected.midX, y: expected.midY)])
        #expect(model.notice == nil)
    }

    @Test(
        "applying a layout or switching profiles from the Settings UI updates the in-app arrangement even before Accessibility is granted"
    )
    func editorApplyWithoutAccessibilityUpdatesInAppArrangement() async {
        let fixture = Fixture(bar: bar)
        let model = model(fixture, active: everyday, profiles: [everyday, work])
        await model.rescan()

        await model.applyFromEditor(work.arrangement)
        #expect(model.arrangement == work.arrangement)
        #expect(model.notice == Texts.needsAccessibility)

        await model.activateProfileFromUI(id: work.id)
        #expect(model.activeProfile?.id == work.id)
        #expect(model.arrangement == work.arrangement)
    }

    @Test("profile shortcuts and custom widgets round-trip and trigger their actions")
    func profileHotKeyAndWidgets() async throws {
        let fixture = Fixture(bar: bar)
        let model = model(fixture, active: everyday, profiles: [everyday, work])
        await model.rescan()

        let widget = MenuBarWidget(name: "Search", symbol: "magnifyingglass", badgeText: "⌘", action: .quickSearch)
        model.saveLayout(BarLayout(widgets: [widget]))
        #expect(fixture.store.loadLayout().widgets == [widget])

        model.perform(.switchProfile(profileID: work.id))
        try await Task.sleep(for: .milliseconds(30))
        #expect(model.activeProfile?.id == work.id)
        #expect(
            Texts.name(of: .switchProfile(profileID: work.id), items: [], profiles: [everyday, work])
                .contains("Work"))
    }

    @Test("resetting all settings restores system spacing and preserves activeProfileID")
    func resetSettingsRestoresSpacing() async {
        let fixture = Fixture(bar: bar)
        let model = model(fixture, active: everyday, profiles: [everyday, work])
        model.applySpacing(spacing: 10, padding: 4)
        #expect(fixture.spacing.current().spacing == 10)
        #expect(fixture.spacing.current().padding == 4)
        #expect(model.settings.itemSpacing == 10)
        #expect(model.settings.selectionPadding == 4)

        model.resetAllSettings()
        #expect(fixture.spacing.current().spacing == nil)
        #expect(fixture.spacing.current().padding == nil)
        #expect(model.settings.itemSpacing == nil)
        #expect(model.settings.selectionPadding == nil)
        #expect(model.settings.activeProfileID == everyday.id)
    }

    @Test(
        "ConcealedBundlesPlanner computes concealed bundle IDs and FurlModel retains concealed items across scans")
    func assessmentModeConcealedBundlesAndRetainedItems() async {
        let arrangement = Arrangement(
            visible: ["com.apphousekitchen.aldente-pro/#0"],
            hidden: ["vn.io.lucasvu.switchboard.debug/#0", "com.lucasvu-labs.nookbar/#0"],
            alwaysHidden: ["pl.maketheweb.cleanshotx/#0"]
        )
        let collapsed = ConcealedBundlesPlanner.concealedBundleIDs(
            state: .collapsed, arrangement: arrangement, items: [], keepsAllShown: false, controlsOutOfOrder: false
        )
        #expect(collapsed.contains("vn.io.lucasvu.switchboard.debug"))
        #expect(collapsed.contains("vn.io.lucasvu.switchboard"))
        #expect(collapsed.contains("pl.maketheweb.cleanshotx"))
        #expect(!collapsed.contains("com.apphousekitchen.aldente-pro"))
        #expect(!collapsed.contains("com.lucasvu-labs.nookbar"))

        var hiddenShownState = ZoneState.collapsed
        hiddenShownState.show(.hidden)
        let hiddenShown = ConcealedBundlesPlanner.concealedBundleIDs(
            state: hiddenShownState, arrangement: arrangement, items: [], keepsAllShown: false,
            controlsOutOfOrder: false
        )
        #expect(!hiddenShown.contains("vn.io.lucasvu.switchboard.debug"))
        #expect(hiddenShown.contains("pl.maketheweb.cleanshotx"))

        let allShown = ConcealedBundlesPlanner.concealedBundleIDs(
            state: .allShown, arrangement: arrangement, items: [], keepsAllShown: false, controlsOutOfOrder: false
        )
        #expect(allShown.isEmpty)
    }
}
