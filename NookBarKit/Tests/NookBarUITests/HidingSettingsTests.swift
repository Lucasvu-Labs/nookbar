import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Settings › Menu Bar's Hiding section: its settings and its notices (R4, R6, R10, R12).
@Suite("Hiding settings")
struct HidingSettingsTests {
    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private func ready(
        bar: FakeMenuBar = FakeMenuBar(), store: FakeSettingsStore = FakeSettingsStore(.zones()),
        uncleanStart: Bool = false, displays: ZoneDisplays? = nil
    ) async -> ZonesController {
        let (controller, _) = ZonesController.fake(
            bar: bar, store: store, uncleanStart: uncleanStart, displays: displays)
        await controller.start()
        controller.noteLaunchScanEnded()
        _ = await wait {
            (controller.visibility == store.settings.menuBar.zonesAtQuit || uncleanStart) && !controller.isChanging
        }
        return controller
    }

    @Test("the settings read from settings.json, and a change is written and takes effect")
    func settings() async {
        var saved = NookBarSettings.zones(zonesAtQuit: .allShown)
        saved.menuBar.iconStyle = .ellipsis
        saved.menuBar.autoCollapseDelay = 12
        let store = FakeSettingsStore(saved)
        let bar = FakeMenuBar()
        let controller = await ready(bar: bar, store: store)
        #expect(controller.iconStyle == .ellipsis)
        #expect(controller.autoCollapseDelay == 12)
        #expect(!controller.autoCollapse)
        var drawn: [IconStyle] = []
        controller.onIconStyleChange = { drawn.append($0) }
        controller.iconStyle = .chevron
        #expect(store.settings.menuBar.iconStyle == .chevron)
        #expect(drawn == [.chevron])
        #expect(controller.dividerLines == false)
        #expect(store.settings.menuBar.dividerLinesChosen == nil)
        controller.dividerLines = true
        #expect(store.settings.menuBar.dividerLines == true)
        #expect(store.settings.menuBar.dividerLinesChosen == true)
        #expect(await wait { bar.item(.hiddenDivider)?.length == 9 })
        #expect(bar.item(.hiddenDivider)?.line == .solid)
        controller.dividerLines = false
        #expect(store.settings.menuBar.dividerLines == false)
        #expect(store.settings.menuBar.dividerLinesChosen == true)
        #expect(await wait { bar.item(.hiddenDivider)?.length == 1 })
        #expect(bar.item(.hiddenDivider)?.line == nil)
        controller.autoCollapse = true
        #expect(store.settings.menuBar.autoCollapse)
    }

    @Test("a delay outside 1 to 60 s is kept within it", .tags(.negative))
    func delayLimits() async {
        let store = FakeSettingsStore(.zones())
        let controller = await ready(store: store)
        controller.autoCollapseDelay = 999
        #expect(controller.autoCollapseDelay == 60)
        #expect(store.settings.menuBar.autoCollapseDelay == 60)
        controller.autoCollapseDelay = 0
        #expect(store.settings.menuBar.autoCollapseDelay == 1)
    }

    @Test("after an unclean session the notice says why every zone is shown, until the user collapses one")
    func uncleanNotice() async {
        let controller = await ready(uncleanStart: true)
        #expect(controller.notices == [.uncleanStart])
        controller.click(.toggleHidden)
        #expect(await wait { controller.notices.isEmpty })
    }

    @Test("a problem and the icon without room each have a notice")
    func notices() async throws {
        let bar = FakeMenuBar()
        let controller = await ready(bar: bar)
        #expect(controller.notices.isEmpty)
        bar.boundary = 2010
        bar.layout()
        #expect(await wait { controller.notices == [.iconWithoutRoom] })
        bar.boundary = 396
        bar.layout()
        let icon = try #require(bar.item(.icon))
        icon.isVisible = false
        #expect(await wait { controller.notices == [.problem(.missing(.icon))] })
    }

    @Test(
        "R6.a of SPEC-FURL-2026-11-20-001: with the LG and the built-in display, no notice says a display is narrower",
        .tags(.negative))
    func twoDisplaysRaiseNoNotice() async {
        let controller = await ready(displays: .both())
        #expect(controller.notices.isEmpty)
    }

    @Test("a normal launch has no notice", .tags(.negative))
    func noNotice() async {
        let controller = await ready()
        #expect(controller.notices.isEmpty)
    }

    @Test("Reset All Settings puts the hiding settings back and keeps the unsettled layout")
    func reset() async {
        var saved = NookBarSettings.zones()
        saved.menuBar.iconStyle = .sparkles
        saved.menuBar.dividerLines = true
        saved.menuBar.dividerLinesChosen = true
        saved.layoutUnsettled = true
        let store = FakeSettingsStore(saved)
        let zones = await ready(store: store)
        var drawn: [IconStyle] = []
        zones.onIconStyleChange = { drawn.append($0) }
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(), zones: zones)
        model.confirmReset()
        #expect(store.settings.menuBar.iconStyle == .nookBar)
        #expect(!store.settings.menuBar.dividerLines)
        #expect(store.settings.menuBar.dividerLinesChosen == nil)
        #expect(store.settings.layoutUnsettled)
        #expect(zones.iconStyle == .nookBar)
        #expect(!zones.dividerLines)
        #expect(drawn == [.nookBar])
    }
}
