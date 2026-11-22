import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// HIDE-09 (R3, R4, R7 of SPEC-FURL-2026-11-10-001): what NookBar remembers of each display, applied to one physical
/// state of the zones, on a fake menu bar that behaves as macOS 27.2 did on this Mac.
@Suite("Display zones")
struct DisplayZonesTests {
    private let a = ZoneDisplays.a
    private let b = ZoneDisplays.b

    private var hiddenShown: ZoneVisibility {
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        return visibility
    }

    final class EventLog {
        var all: [ZoneEvent] = []

        var restored: Bool {
            all.contains { event in
                if case .restored = event { true } else { false }
            }
        }

        /// The causes of the changes, in order.
        var causes: [ZonesController.Cause] {
            all.compactMap { event in
                if case .changed(_, let cause, _, _, _, _) = event { cause } else { nil }
            }
        }
    }

    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private func settings(
        zonesAtQuit: ZoneVisibility = .collapsed, autoCollapse: Bool = true, records: [DisplayRecord] = []
    ) -> NookBarSettings {
        var settings = NookBarSettings.zones(zonesAtQuit: zonesAtQuit, autoCollapse: autoCollapse)
        settings.menuBar.displays = DisplayRecords(records)
        return settings
    }

    /// A controller whose items are placed; unless `scanEnded` is false, the launch scan has ended and the zones were
    /// restored.
    private func ready(
        store: FakeSettingsStore, displays: ZoneDisplays, time: FakeTime = FakeTime(), unclean: Bool = false,
        scanEnded: Bool = true
    ) async -> (ZonesController, FakeMenuBar, EventLog) {
        let bar = FakeMenuBar()
        let (controller, _) = ZonesController.fake(
            bar: bar, store: store, uncleanStart: unclean, time: time, displays: displays)
        let events = EventLog()
        controller.onEvent = { events.all.append($0) }
        await controller.start()
        if scanEnded {
            controller.noteLaunchScanEnded()
            _ = await wait { (events.restored || unclean) && !controller.isChanging }
        }
        return (controller, bar, events)
    }

    @Test("R4.a: Hidden opened from a display set to Off stays; from one that follows the shared setting it collapses")
    func autoCollapsePerDisplay() async {
        let time = FakeTime()
        let store = FakeSettingsStore(settings(records: [DisplayRecord(display: a, autoCollapse: .off)]))
        let (controller, _, events) = await ready(store: store, displays: .both(), time: time)
        controller.click(.toggleHidden, from: a)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        try? await Task.sleep(for: .milliseconds(60))
        #expect(controller.visibility == hiddenShown)
        #expect(!time.sleeps.contains(.seconds(5)))
        controller.click(.toggleHidden, from: b)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        controller.click(.toggleHidden, from: b)
        #expect(await wait { events.causes.last == .autoCollapse && controller.visibility == .collapsed })
        #expect(time.sleeps.contains(.seconds(5)))
    }

    @Test("R4.b: a display change that brings the icon to another display applies that display's zones 1 s later")
    func displayChangeAppliesTheRecord() async {
        let time = FakeTime()
        let store = FakeSettingsStore(
            settings(
                zonesAtQuit: .collapsed, autoCollapse: false,
                records: [DisplayRecord(display: a, zones: hiddenShown), DisplayRecord(display: b, zones: .collapsed)]))
        let displays = ZoneDisplays.both(icon: a)
        let (controller, _, events) = await ready(store: store, displays: displays, time: time)
        #expect(await wait { controller.visibility == hiddenShown })
        displays.icon = b
        controller.displaysChanged()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(time.sleeps.contains(.seconds(1)))
        #expect(events.causes.last == .display)
        displays.icon = a
        controller.displaysChanged()
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        #expect(events.causes.last == .display)
    }

    @Test("R4.c: after an unclean start a display change never collapses a zone", .tags(.negative))
    func uncleanStartKeepsEveryZone() async {
        let time = FakeTime()
        let store = FakeSettingsStore(settings(records: [DisplayRecord(display: b, zones: .collapsed)]))
        let displays = ZoneDisplays.both(icon: a)
        let (controller, _, _) = await ready(store: store, displays: displays, time: time, unclean: true)
        #expect(controller.visibility == .allShown)
        displays.icon = b
        controller.displaysChanged()
        #expect(await wait { time.sleeps.contains(.seconds(1)) })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
    }

    @Test("R4.d: a clean launch restores the record of the display that shows the icon, else the shared zones")
    func restoreByDisplay() async {
        let store = FakeSettingsStore(
            settings(
                zonesAtQuit: .allShown, autoCollapse: false, records: [DisplayRecord(display: a, zones: .collapsed)]))
        let (controller, _, events) = await ready(store: store, displays: .both(icon: a))
        #expect(await wait { controller.visibility == .collapsed })
        #expect(events.all.contains(.restored(.collapsed)))
        let other = FakeSettingsStore(
            settings(
                zonesAtQuit: hiddenShown, autoCollapse: false, records: [DisplayRecord(display: a, zones: .collapsed)]))
        let (unknown, _, _) = await ready(store: other, displays: .both(icon: b))
        #expect(await wait { unknown.visibility == hiddenShown })
    }

    @Test("an arrow pressed on another display's menu bar counts for that display (HIDE-09, review W5)")
    func arrowPressCountsForItsDisplay() async {
        let store = FakeSettingsStore(settings(zonesAtQuit: .allShown, autoCollapse: false))
        let (controller, bar, _) = await ready(store: store, displays: .both(icon: a))
        controller.dividerGap = .arrow
        controller.pressDisplay = { b }
        let hiddenExtension = bar.item(.hiddenExtension)
        #expect(await wait { hiddenExtension?.line == .arrow })
        hiddenExtension?.press()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(controller.displayRecords.record(for: b)?.zones == .collapsed)
    }

    @Test(
        "R4.e: Hidden opened from the built-in display keeps one set of lengths, the two displays' spanning pair (R1.d of SPEC-FURL-2026-11-22-002), and A's record",
        .tags(.negative))
    func onePhysicalState() async {
        let store = FakeSettingsStore(
            settings(autoCollapse: false, records: [DisplayRecord(display: a, zones: .collapsed)]))
        let (controller, bar, _) = await ready(store: store, displays: .both(icon: a))
        controller.click(.toggleHidden, from: b)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        #expect(controller.displayRecords.record(for: b)?.zones == hiddenShown)
        #expect(controller.displayRecords.record(for: a)?.zones == .collapsed)
        #expect(bar.items.count == 5)
        #expect(bar.item(.alwaysHiddenDivider)?.length == 1200)
        #expect(bar.item(.alwaysHiddenExtension)?.length == 700)
    }

    @Test(
        "R4.f: a display change before the launch restore keeps every zone shown; the restore then uses its record",
        .tags(.negative))
    func displayChangeBeforeTheRestore() async {
        let time = FakeTime()
        let store = FakeSettingsStore(
            settings(
                zonesAtQuit: .allShown, autoCollapse: false, records: [DisplayRecord(display: b, zones: .collapsed)]))
        let displays = ZoneDisplays.both(icon: a)
        let (controller, _, _) = await ready(store: store, displays: displays, time: time, scanEnded: false)
        displays.icon = b
        controller.displaysChanged()
        #expect(await wait { time.sleeps.contains(.seconds(1)) })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed })
    }

    @Test("R3.c: a display unplugged and plugged in again keeps its choice: Hidden opened from it stays")
    func replugKeepsTheChoice() async {
        let time = FakeTime()
        let store = FakeSettingsStore(settings(records: [DisplayRecord(display: b, autoCollapse: .off)]))
        let displays = ZoneDisplays([ZoneDisplays.mainA])
        let (controller, _, _) = await ready(store: store, displays: displays, time: time)
        displays.connected = [ZoneDisplays.mainA, ZoneDisplays.builtInB]
        controller.displaysChanged()
        controller.click(.toggleHidden, from: b)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        try? await Task.sleep(for: .milliseconds(60))
        #expect(controller.visibility == hiddenShown)
        #expect(controller.autoCollapseChoice(for: b) == .off)
    }

    @Test("R3: quitting writes each display's zones, the most recently used first, with the shared zones")
    func quittingWritesTheRecords() async {
        let store = FakeSettingsStore(settings(autoCollapse: false))
        let (controller, _, _) = await ready(store: store, displays: .both(icon: a))
        controller.click(.toggleHidden, from: b)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        #expect(store.settings.menuBar.displays.count == 0)
        controller.saveState()
        #expect(store.settings.menuBar.zonesAtQuit == hiddenShown)
        #expect(store.settings.menuBar.displays.records.map(\.display) == [b, a])
        #expect(store.settings.menuBar.displays.record(for: b)?.zones == hiddenShown)
        #expect(store.settings.menuBar.displays.record(for: a)?.zones == .collapsed)
        #expect(controller.diagnostics.rememberedDisplays == 2)
    }

    @Test("R3: a display's auto-collapse choice is written at once, and an unchanged one is not written again")
    func choiceIsWrittenAtOnce() async {
        let store = FakeSettingsStore(settings(autoCollapse: false))
        let (controller, _, _) = await ready(store: store, displays: .both(icon: a))
        let before = store.updates
        controller.setAutoCollapseChoice(.off, for: b)
        #expect(controller.autoCollapseChoice(for: b) == .off)
        #expect(store.settings.menuBar.displays.autoCollapseChoice(for: b) == .off)
        #expect(store.updates == before + 1)
        controller.setAutoCollapseChoice(.off, for: b)
        #expect(store.updates == before + 1)
    }

    @Test("R7.b: a change from the second display says so by its place, never its key")
    func changeNamesTheDisplay() async {
        let (controller, _, events) = await ready(
            store: FakeSettingsStore(settings(autoCollapse: false)), displays: .both(icon: a))
        controller.click(.toggleHidden, from: b)
        #expect(
            await wait {
                events.all.contains(
                    .changed(
                        hiddenShown, cause: .click,
                        lengths: CollapsedPair(
                            dividerLength: 1200, extensionLength: 700, narrowestWidth: 1512, widestWidth: 2560),
                        width: 2560,
                        display: DisplayPosition(index: 2, count: 2), windows: DisplayPosition(index: 1, count: 2)))
            })
        #expect(!events.all.map(\.logLine).joined().contains(b.uuid))
    }

    @Test("quitting right after a display change applies no record (review F1)", .tags(.negative))
    func quittingStopsTheDisplayCheck() async {
        let time = FakeTime()
        let displays = ZoneDisplays.both(icon: a)
        // B's record shows Hidden, which, unlike a collapse, no check of NookBar's removed items would refuse.
        let (controller, _, events) = await ready(
            store: FakeSettingsStore(
                settings(
                    zonesAtQuit: .collapsed, autoCollapse: false,
                    records: [DisplayRecord(display: b, zones: hiddenShown)])),
            displays: displays, time: time)
        displays.icon = b
        controller.displaysChanged()
        controller.removeAll()
        try? await Task.sleep(for: .milliseconds(80))
        #expect(!events.causes.contains(.display))
    }

    @Test(
        "a display change while the icon's display is unknown does not make the next one apply a record (review F2)",
        .tags(.negative))
    func unknownIconDisplayIsNoChange() async {
        let time = FakeTime()
        let displays = ZoneDisplays.both(icon: a)
        let (controller, _, events) = await ready(
            store: FakeSettingsStore(
                settings(
                    zonesAtQuit: .collapsed, autoCollapse: false,
                    records: [DisplayRecord(display: a, zones: .collapsed)])),
            displays: displays, time: time)
        controller.click(.toggleHidden, from: b)
        #expect(await wait { controller.visibility == hiddenShown && !controller.isChanging })
        displays.icon = nil
        controller.displaysChanged()
        #expect(await wait { time.sleeps.contains(.seconds(1)) })
        displays.icon = a
        controller.displaysChanged()
        try? await Task.sleep(for: .milliseconds(80))
        #expect(controller.visibility == hiddenShown)
        #expect(!events.causes.contains(.display))
    }

    @Test(
        "a restore while the icon's display is unknown lets the first display known for it apply nothing (review F2)",
        .tags(.negative))
    func firstKnownDisplayAppliesNothing() async {
        let time = FakeTime()
        let displays = ZoneDisplays.both(icon: a)
        displays.icon = nil
        let (controller, _, events) = await ready(
            store: FakeSettingsStore(
                settings(
                    zonesAtQuit: .collapsed, autoCollapse: false,
                    records: [DisplayRecord(display: a, zones: hiddenShown)])),
            displays: displays, time: time)
        #expect(controller.visibility == .collapsed)
        displays.icon = a
        controller.displaysChanged()
        #expect(await wait { time.sleeps.contains(.seconds(1)) })
        try? await Task.sleep(for: .milliseconds(80))
        #expect(controller.visibility == .collapsed)
        #expect(!events.causes.contains(.display))
    }

    @Test("a display change brings the icon's display's record to the front, also one with no zones yet (R3)")
    func iconDisplayComesFirst() async {
        let time = FakeTime()
        let displays = ZoneDisplays.both(icon: b)
        let store = FakeSettingsStore(
            settings(
                autoCollapse: false,
                records: [DisplayRecord(display: b, zones: .collapsed), DisplayRecord(display: a, autoCollapse: .off)]))
        let (controller, _, _) = await ready(store: store, displays: displays, time: time)
        #expect(controller.displayRecords.records.map(\.display) == [b, a])
        displays.icon = a
        controller.displaysChanged()
        #expect(await wait { controller.displayRecords.records.first?.display == a })
    }

    @Test("Reset All Settings forgets every display's record", .tags(.negative))
    func resetForgets() async {
        let store = FakeSettingsStore(
            settings(autoCollapse: false, records: [DisplayRecord(display: b, autoCollapse: .off)]))
        let (controller, _, _) = await ready(store: store, displays: .both(icon: a))
        store.update(NookBarSettings.defaults)
        controller.reloadSettings()
        #expect(controller.displayRecords.count == 0)
        #expect(controller.autoCollapseChoice(for: b) == .sameAsAll)
    }
}
