import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Settings › Menu Bar's notch switch and Displays section (R2, R3, R6 of SPEC-FURL-2026-11-10-001), through the model
/// the views read.
@Suite("Displays section")
struct DisplaysSectionTests {
    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private func placed(_ store: FakeSettingsStore, displays: ZoneDisplays) async -> ZonesController {
        let (controller, _) = ZonesController.fake(store: store, displays: displays)
        await controller.start()
        return controller
    }

    @Test("R6.c: with one display there is no Displays section", .tags(.negative))
    func oneDisplay() async {
        let controller = await placed(FakeSettingsStore(.zones()), displays: ZoneDisplays([ZoneDisplays.mainA]))
        #expect(controller.displayRows.isEmpty)
    }

    @Test("R6: with two displays each has a row, the main display first, by the name macOS gives it")
    func twoDisplays() async {
        let controller = await placed(FakeSettingsStore(.zones()), displays: .both())
        #expect(
            controller.displayRows == [
                ZonesController.DisplayRow(key: ZoneDisplays.a, name: "Studio", position: 1),
                ZonesController.DisplayRow(key: ZoneDisplays.b, name: "Built-in", position: 2),
            ])
        #expect(controller.displayRows.map(\.title) == ["Studio", "Built-in"])
    }

    @Test("a display plugged in later gets its row; one without a UUID, or without a name, is listed by its place")
    func rowsFollowTheDisplays() async {
        let displays = ZoneDisplays([ZoneDisplays.mainA])
        let controller = await placed(FakeSettingsStore(.zones()), displays: displays)
        var unnamed = ZoneDisplays.builtInB
        unnamed.name = nil
        var keyless = ZoneDisplays.builtInB
        keyless.key = nil
        displays.connected = [ZoneDisplays.mainA, keyless]
        controller.displaysChanged()
        #expect(controller.displayRows.map(\.key) == [ZoneDisplays.a])
        displays.connected = [ZoneDisplays.mainA, unnamed]
        controller.displaysChanged()
        #expect(controller.displayRows.map(\.title) == ["Studio", "Display 2"])
    }

    @Test("each auto-collapse choice has words of its own")
    func choiceTitles() {
        let titles = AutoCollapseChoice.allCases.map(\.title)
        #expect(titles == ["Same as all displays", "Collapse automatically", "Keep shown"])
    }

    @Test("R2: the notch switch is off by default and writes settings.json at once")
    func notchSwitch() async {
        let store = FakeSettingsStore(.zones())
        let controller = await placed(store, displays: .both())
        #expect(!controller.moveFromNotch)
        controller.moveFromNotch = true
        #expect(controller.moveFromNotch)
        #expect(store.settings.menuBar.moveFromNotch)
    }

    @Test(
        "R6 of SPEC-FURL-2026-11-20-003: Show Hidden items on a display with room is on by default and writes at once")
    func roomSwitch() async {
        let store = FakeSettingsStore(.defaults)
        let controller = await placed(store, displays: .both())
        #expect(controller.showsHiddenWithRoom)
        controller.showsHiddenWithRoom = false
        #expect(!controller.showsHiddenWithRoom)
        #expect(!store.settings.menuBar.showsHiddenWithRoom)
    }

    @Test("Reset All Settings turns the notch switch off and forgets every display's choice", .tags(.negative))
    func resetForgets() async {
        var settings = NookBarSettings.zones()
        settings.menuBar.moveFromNotch = true
        settings.menuBar.displays = DisplayRecords([DisplayRecord(display: ZoneDisplays.b, autoCollapse: .off)])
        let store = FakeSettingsStore(settings)
        let controller = await placed(store, displays: .both())
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(), zones: controller)
        model.confirmReset()
        #expect(!controller.moveFromNotch)
        #expect(controller.autoCollapseChoice(for: ZoneDisplays.b) == .sameAsAll)
        #expect(store.settings.menuBar.displays.count == 0)
    }
}
