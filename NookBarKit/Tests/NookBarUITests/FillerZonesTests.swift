import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The Hidden zone's filler in NookBar's zones (SPEC-FURL-2026-11-24-004), on the fake menu bar of the 2560 pt display
/// with the 1512 pt built-in display connected: six items, the filler's length when Hidden collapses, and how NookBar
/// hides without it.
@Suite("Filler zones")
struct FillerZonesTests {
    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    final class EventLog {
        var all: [ZoneEvent] = []
        var lines: [String] { all.map(\.logLine) }
    }

    /// A fake bar whose icon's window starts at `iconX`: the icon is 24 pt long, so its window is 40 pt wide.
    private func bar(iconX: Double) -> FakeMenuBar {
        let bar = FakeMenuBar()
        bar.rightEdge = iconX + 40
        return bar
    }

    /// A controller that is placed and has every zone shown, before the launch scan ends.
    private func started(
        _ bar: FakeMenuBar, displays: ZoneDisplays? = .both()
    ) async -> (ZonesController, EventLog) {
        let (controller, _) = ZonesController.fake(bar: bar, displays: displays)
        let events = EventLog()
        controller.onEvent = { events.all.append($0) }
        await controller.start()
        return (controller, events)
    }

    /// The same once the launch scan has ended and the zones collapsed, as saved.
    private func collapsed(
        _ bar: FakeMenuBar, displays: ZoneDisplays? = .both()
    ) async -> (ZonesController, EventLog) {
        let (controller, events) = await started(bar, displays: displays)
        controller.noteLaunchScanEnded()
        _ = await wait { controller.visibility == .collapsed && !controller.isChanging }
        return (controller, events)
    }

    private func length(_ control: ControlItem, on bar: FakeMenuBar) -> Double? {
        bar.item(control)?.lengthValue
    }

    // MARK: - R1

    @Test("R1.a: NookBar makes six items, the filler after the hidden extension, and says where it placed them")
    func makesSixItems() async throws {
        let bar = bar(iconX: 2097)
        bar.placesLater = true
        let (controller, events) = await started(bar)
        #expect(
            bar.made == [
                .icon, .hiddenExtension, .hiddenFiller, .hiddenDivider, .alwaysHiddenExtension, .alwaysHiddenDivider,
            ])
        #expect(bar.madeAfterPlacement == [true, true, true, true, true, true])
        #expect(bar.items.map(\.control) == ControlItem.allCases)
        #expect(controller.isPlaced)
        #expect(bar.item(.hiddenFiller)?.isVisible == true)
        #expect(length(.hiddenFiller, on: bar) == 0)
        let placed = try #require(events.lines.first { $0.hasPrefix("Placed NookBar's") })
        #expect(
            placed
                == "Placed NookBar's 6 items: always-hidden-divider at 2017, always-hidden-extension at 2033, "
                + "hidden-divider at 2049, hidden-filler at 2065, hidden-extension at 2081, icon at 2097")
    }

    @Test("R1.b: quitting removes the filler with the dividers and the extensions")
    func removesSixItems() async {
        let bar = bar(iconX: 2097)
        let (controller, _) = await collapsed(bar)
        let filler = bar.item(.hiddenFiller)
        controller.removeAll()
        #expect(filler?.removed == true)
        #expect(bar.items.map(\.control) == [.icon])
    }

    // MARK: - R2

    @Test("R2.a, R2.f: Hidden collapsed on the wide display gives the filler 117 pt for an icon at x 2097")
    func lengthOnCollapse() async {
        let bar = bar(iconX: 2097)
        let (controller, events) = await collapsed(bar)
        #expect(length(.hiddenFiller, on: bar) == 117)
        #expect(length(.hiddenDivider, on: bar) == 1200)
        #expect(length(.hiddenExtension, on: bar) == 700)
        #expect(bar.item(.hiddenExtension)?.frame == ScreenRect(x: 1381, y: 1408, width: 716, height: 33))
        #expect(bar.item(.hiddenFiller)?.frame == ScreenRect(x: 1248, y: 1408, width: 133, height: 33))
        #expect(bar.item(.hiddenFiller)?.drawn == true)
        #expect(bar.item(.hiddenDivider)?.drawn == false)
        #expect(events.lines.contains("Filler: 117 pt for an icon at x 2097"))
        #expect(controller.canArrange)
        #expect(!controller.isOutOfOrder)
    }

    @Test("R2.b: an icon left of where the « can show leaves the filler at 0 pt, and nothing is logged for it")
    func noLengthLeftOfTheThreshold() async {
        let bar = bar(iconX: 1970)
        let (_, events) = await collapsed(bar)
        #expect(length(.hiddenFiller, on: bar) == 0)
        #expect(length(.hiddenDivider, on: bar) == 1200)
        #expect(!events.lines.contains { $0.hasPrefix("Filler:") })
    }

    @Test("R2.c: with NookBar's windows on the narrower display the filler stays at 0 pt", .tags(.negative))
    func noLengthOnTheNarrowerDisplay() async {
        let bar = bar(iconX: 2097)
        bar.moveWindows(to: .builtIn)
        let (_, events) = await collapsed(bar, displays: .both(icon: ZoneDisplays.b))
        #expect(length(.hiddenFiller, on: bar) == 0)
        #expect(!events.lines.contains { $0.hasPrefix("Filler:") })
    }

    @Test("R2.d: one display keeps its even pair and a filler of 0 pt", .tags(.negative))
    func noLengthWithOneDisplay() async {
        let bar = bar(iconX: 2350)
        let (_, events) = await collapsed(bar, displays: ZoneDisplays([ZoneDisplays.mainA]))
        #expect(length(.hiddenFiller, on: bar) == 0)
        #expect(length(.hiddenDivider, on: bar) == 1080)
        #expect(length(.hiddenExtension, on: bar) == 1080)
        #expect(!events.lines.contains { $0.hasPrefix("Filler:") })
    }

    // MARK: - R3

    @Test("R3.a, R3.b: the filler keeps its length while the icon moves a little, and follows it past 40 pt")
    func followsTheIconPastTheBand() async {
        let bar = bar(iconX: 2097)
        let (controller, events) = await collapsed(bar)
        #expect(length(.hiddenFiller, on: bar) == 117)
        // Another app's item right of the icon grows by 23 pt: the divider would start at +23.
        bar.rightEdge = 2120 + 40
        bar.layout()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(length(.hiddenFiller, on: bar) == 117)
        // And by 30 pt more: +53 is past the band.
        bar.rightEdge = 2150 + 40
        bar.layout()
        #expect(await wait { self.length(.hiddenFiller, on: bar) == 170 })
        #expect(events.lines.contains("Filler: 170 pt for an icon at x 2150"))
        #expect(bar.item(.hiddenFiller)?.frame.maxX == bar.item(.hiddenExtension)?.frame.minX)
        #expect(!controller.isOutOfOrder)
    }

    @Test("R3: with every window covered, as under Mission Control, the filler keeps its length")
    func keepsItsLengthWhileCovered() async {
        let bar = bar(iconX: 2097)
        let (controller, events) = await collapsed(bar)
        #expect(length(.hiddenFiller, on: bar) == 117)
        let sets = bar.item(.hiddenFiller)?.lengths.count
        // Covered windows say nothing of where the icon is: the length may not go to 0 and come back.
        bar.covered = true
        try? await Task.sleep(for: .milliseconds(80))
        #expect(bar.item(.icon)?.drawn == false)
        #expect(length(.hiddenFiller, on: bar) == 117)
        #expect(bar.item(.hiddenFiller)?.lengths.count == sets)
        bar.covered = false
        try? await Task.sleep(for: .milliseconds(80))
        #expect(bar.item(.icon)?.drawn == true)
        #expect(length(.hiddenFiller, on: bar) == 117)
        #expect(bar.item(.hiddenFiller)?.lengths.count == sets)
        #expect(events.lines.filter { $0.hasPrefix("Filler:") } == ["Filler: 117 pt for an icon at x 2097"])
        #expect(!controller.isOutOfOrder)
    }

    @Test("R2.c: on the narrower display's bar the filler goes to 0 pt, and takes its length again on the wide one")
    func followsTheDisplayInUse() async {
        let bar = bar(iconX: 2097)
        let displays = ZoneDisplays.both()
        let (controller, _) = await collapsed(bar, displays: displays)
        #expect(length(.hiddenFiller, on: bar) == 117)
        // The owner clicks on the built-in display: macOS moves NookBar's windows to its bar.
        displays.icon = ZoneDisplays.b
        bar.moveWindows(to: .builtIn)
        #expect(await wait { self.length(.hiddenFiller, on: bar) == 0 })
        #expect(length(.hiddenDivider, on: bar) == 1200)
        #expect(length(.hiddenExtension, on: bar) == 700)
        // And back on the wide display, the icon's window at x 2097 again.
        displays.icon = ZoneDisplays.a
        bar.moveWindows(to: FakeMenuBar.Geometry(screenWidth: 2560, rightEdge: 2137, boundary: 396, cap: 1200))
        #expect(await wait { self.length(.hiddenFiller, on: bar) == 117 })
        #expect(length(.hiddenDivider, on: bar) == 1200)
        #expect(length(.hiddenExtension, on: bar) == 700)
        #expect(!controller.isOutOfOrder)
    }

    @Test("R3.c, INV2: the filler is 0 pt whenever Hidden shows, and takes its length again at the next collapse")
    func zeroWhileHiddenShows() async {
        let bar = bar(iconX: 2097)
        let (controller, _) = await collapsed(bar)
        #expect(length(.hiddenFiller, on: bar) == 117)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility.isShown(.hidden) && !controller.isChanging })
        #expect(length(.hiddenFiller, on: bar) == 0)
        #expect(bar.item(.hiddenFiller)?.isVisible == true)
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(length(.hiddenFiller, on: bar) == 117)
    }

    // MARK: - R4

    @Test(
        "R4.a: a filler at the left end of the bar stays at 0 pt and the pair hides as it does today", .tags(.negative))
    func hidesWithTheFillerElsewhere() async throws {
        let bar = bar(iconX: 2097)
        let (controller, events) = await started(bar)
        // As right after an update: macOS puts the new item at the left end, left of the always-hidden pair.
        bar.move(try #require(bar.item(.hiddenFiller)), to: 0)
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(length(.hiddenFiller, on: bar) == 0)
        #expect(length(.hiddenDivider, on: bar) == 1200)
        #expect(length(.hiddenExtension, on: bar) == 700)
        #expect(bar.item(.hiddenExtension)?.frame == ScreenRect(x: 1381, y: 1408, width: 716, height: 33))
        #expect(bar.item(.hiddenDivider)?.drawn == false)
        #expect(controller.canArrange)
        #expect(!controller.isOutOfOrder)
        #expect(controller.notices.isEmpty)
        #expect(!events.all.contains { if case .problem = $0 { true } else { false } })
        #expect(!events.lines.contains { $0.hasPrefix("Filler:") })
    }

    @Test("R4: a filler drawn away from its place goes to 0 pt, also while the extension has no room", .tags(.negative))
    func losesItsLengthWhenDrawnElsewhere() async throws {
        let bar = bar(iconX: 2097)
        let (controller, _) = await collapsed(bar)
        #expect(length(.hiddenFiller, on: bar) == 117)
        // The long filler now sits right of the icon, and the front app's menus leave the extension no room: a bar
        // lays its items out from the right, so a filler it draws beside an extension it does not is out of place.
        bar.boundary = 1500
        bar.move(try #require(bar.item(.hiddenFiller)), to: bar.items.count - 1)
        #expect(bar.item(.hiddenFiller)?.drawn == true)
        #expect(bar.item(.hiddenExtension)?.drawn == false)
        #expect(await wait { self.length(.hiddenFiller, on: bar) == 0 })
        #expect(!controller.isOutOfOrder)
    }

    @Test("R4.b: a filler the user turned off is no missing item, and the pair hides", .tags(.negative))
    func hidesWithTheFillerOff() async {
        let bar = bar(iconX: 2097)
        let (controller, events) = await started(bar)
        bar.item(.hiddenFiller)?.visibleValue = false
        bar.layout()
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(length(.hiddenDivider, on: bar) == 1200)
        #expect(bar.item(.hiddenDivider)?.drawn == false)
        #expect(controller.notices.isEmpty)
        #expect(!events.all.contains { if case .problem = $0 { true } else { false } })
        #expect(bar.item(.hiddenFiller)?.visibilitySets == 0)
    }

    @Test("R4: a filler AppKit never places raises no flag, and the pair hides", .tags(.negative))
    func hidesWithTheFillerUnplaced() async {
        let bar = bar(iconX: 2097)
        bar.placesLater = true
        bar.holds = [.hiddenFiller]
        let (controller, events) = await started(bar)
        #expect(controller.isPlaced)
        #expect(!events.all.contains(.problem(.notPlaced)))
        #expect(controller.notices.isEmpty)
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(length(.hiddenFiller, on: bar) == 0)
        #expect(length(.hiddenDivider, on: bar) == 1200)
        #expect(bar.item(.hiddenDivider)?.drawn == false)
    }

    @Test("R4.c, INV4: a dropped filler goes to 0 pt for the session, says so once, and lowers no pair")
    func turnsADroppedFillerOff() async {
        let bar = bar(iconX: 2097)
        let (controller, events) = await collapsed(bar)
        #expect(length(.hiddenFiller, on: bar) == 117)
        // macOS drops it: its window keeps its place, and the extension, which follows the icon 60 pt left, comes to
        // lie under it.
        bar.drops = [.hiddenFiller]
        bar.rightEdge = 2037 + 40
        bar.layout()
        #expect(bar.item(.hiddenFiller)?.frame == ScreenRect(x: 1248, y: 1408, width: 133, height: 33))
        #expect(bar.item(.hiddenExtension)?.frame.minX == 1321)
        #expect(await wait { self.length(.hiddenFiller, on: bar) == 0 })
        #expect(events.lines.filter { $0 == "Filler: off after a drop" }.count == 1)
        #expect(length(.hiddenDivider, on: bar) == 1200)
        #expect(length(.hiddenExtension, on: bar) == 700)
        #expect(controller.collapsedPair.dividerLength == 1200)
        #expect(!events.all.contains { if case .dropped = $0 { true } else { false } })
        // It stays off at the next collapse.
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility.isShown(.hidden) && !controller.isChanging })
        controller.click(.toggleHidden)
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        #expect(length(.hiddenFiller, on: bar) == 0)
        #expect(events.lines.filter { $0 == "Filler: off after a drop" }.count == 1)
    }

    // MARK: - R7

    @Test("R7.a: the press shield facts of a collapsed Hidden give the filler a shield left of the extension's")
    func pressShieldsCoverTheFiller() async {
        let bar = bar(iconX: 2097)
        let (controller, _) = await collapsed(bar)
        let rects = PressShield.rects(
            for: controller.pressShieldFacts, displays: [ZoneDisplays.mainA, ZoneDisplays.builtInB])
        #expect(rects[.hiddenFiller] == ScreenRect(x: 1244, y: 1410, width: 137, height: 30))
        #expect(rects[.hiddenExtension] == ScreenRect(x: 1381, y: 1410, width: 716, height: 30))
        #expect(rects.count == 2)
    }

    // MARK: - R5

    private static func upgradedBar() -> FakeArrangeBar {
        let bar = FakeArrangeBar([
            .own(.hiddenFiller), .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"),
            .own(.hiddenDivider), .own(.hiddenExtension), .own(.icon), .item("a"), .item("b"),
        ])
        bar.allowsControlDrags = true
        return bar
    }

    @Test(
        "R5.a: a reading that finds the filler at the left end drags it to just left of the extension, once a session")
    func repairsAMisplacedFillerOnce() async {
        let rig = LayoutRig(bar: Self.upgradedBar())
        rig.note(.record)
        #expect(await rig.settle { rig.controller.lastArrangement?.kind == .repair })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(
            rig.bar.slots == [
                .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"), .own(.hiddenDivider),
                .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon), .item("a"), .item("b"),
            ])
        // Moved away again in the same session, it is left alone.
        rig.bar.slots = Self.upgradedBar().slots
        let drags = rig.dragger.drags.count
        rig.note(.record)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.dragger.drags.count == drags)
    }

    @Test("R5.b: a bar without the filler, or with it in place, is not repaired for it", .tags(.negative))
    func noRepairWithoutAMisplacedFiller() async {
        let five = LayoutRig()
        five.note(.record)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(five.dragger.drags.isEmpty)
        #expect(five.controller.lastArrangement == nil)
        let inPlace = FakeArrangeBar([
            .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"), .own(.hiddenDivider),
            .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon), .item("a"), .item("b"),
        ])
        let six = LayoutRig(bar: inPlace)
        six.note(.record)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(six.dragger.drags.isEmpty)
        #expect(six.controller.lastArrangement == nil)
    }

    @Test(
        "R5.c: a copy that only records drags, or has no Accessibility, moves nothing for the filler", .tags(.negative))
    func noRepairWithoutDrags() async {
        let recording = LayoutRig(bar: Self.upgradedBar(), recordsDrags: true)
        recording.note(.record)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(recording.dragger.drags.isEmpty)
        #expect(recording.controller.lastArrangement == nil)
        let untrusted = LayoutRig(bar: Self.upgradedBar(), accessibility: false)
        untrusted.note(.record)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(untrusted.dragger.drags.isEmpty)
        #expect(untrusted.controller.lastArrangement == nil)
    }

    // MARK: - SPEC-FURL-2026-11-24-005 (trimmed control margins while shown)

    @Test(
        "SPEC-005 R2.a, R3.a, U3, INV2, INV4: trimmed controls shrink to 1 pt when shown and untrim to 16 pt margins when collapsed"
    )
    func trimmedControlsShrinkWhenShownAndUntrimWhenCollapsed() async {
        let bar = bar(iconX: 2097)
        let trimmer = FakeMarginTrimmer(available: true)
        bar.marginTrimmer = trimmer
        let (controller, _) = await started(bar)

        let controls: [ControlItem] = [
            .alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenFiller, .hiddenExtension,
        ]
        for control in controls {
            let item = bar.item(control)
            #expect(item?.isTrimmed == true)
            #expect(item?.lengthValue == 1)
            #expect(item?.frame.width == 1)
            #expect(item?.visibilitySets == 0)
        }
        #expect(bar.item(.hiddenDivider)?.frame.minX == 2094)
        #expect(bar.item(.hiddenFiller)?.frame.minX == 2095)
        #expect(bar.item(.hiddenExtension)?.frame.minX == 2096)
        #expect(bar.item(.icon)?.isTrimmed == false)
        #expect(bar.item(.icon)?.frame.width == 40)
        #expect(bar.item(.icon)?.visibilitySets == 0)

        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })

        #expect(bar.item(.hiddenDivider)?.isTrimmed == false)
        #expect(bar.item(.hiddenFiller)?.isTrimmed == false)
        #expect(bar.item(.hiddenExtension)?.isTrimmed == false)
        #expect(bar.item(.hiddenDivider)?.lengthValue == 1200)
        #expect(bar.item(.hiddenFiller)?.lengthValue == 117)
        #expect(bar.item(.hiddenExtension)?.lengthValue == 700)
        #expect(bar.item(.hiddenFiller)?.frame == ScreenRect(x: 1248, y: 1408, width: 133, height: 33))
        #expect(bar.item(.hiddenExtension)?.frame == ScreenRect(x: 1381, y: 1408, width: 716, height: 33))

        for control in ControlItem.allCases {
            #expect(bar.item(control)?.windowWidthsSeen.contains(0) == false)
        }
    }

    @Test(
        "SPEC-25-001 R1.a, R3: beginArranging keeps controls trimmed at 1 pt without animated flicker, selective setUntrimmedControls untrims only requested items, and endArranging retrims even when collapse is refused",
        .tags(.negative))
    func arrangingKeepsControlsTrimmedAndUntrimsSelectively() async {
        let bar = bar(iconX: 2097)
        bar.marginTrimmer = FakeMarginTrimmer(available: true)
        let store = FakeSettingsStore(.zones(zonesAtQuit: .collapsed))
        let (controller, _) = ZonesController.fake(bar: bar, store: store, displays: .both())
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })

        // Open Hidden first (`1 pt` trimmed), leaving Always hidden collapsed (`1200/700`).
        controller.showHiddenItems()
        #expect(
            await wait {
                controller.visibility.isShown(.hidden) && !controller.visibility.isShown(.alwaysHidden)
                    && !controller.isChanging
            })
        #expect(bar.item(.hiddenDivider)?.frame.width == 1)
        #expect(bar.item(.hiddenFiller)?.frame.width == 1)
        #expect(bar.item(.hiddenExtension)?.frame.width == 1)
        bar.item(.hiddenDivider)?.windowWidthsSeen.removeAll()
        bar.item(.hiddenFiller)?.windowWidthsSeen.removeAll()
        bar.item(.hiddenExtension)?.windowWidthsSeen.removeAll()

        // R1.a: `beginArranging()` animates Always hidden open while Hidden is ALREADY open at 1 pt:
        // Hidden's 3 items must stay 1 pt throughout (never flickering to 16 or 17 pt), and all 5 end at 1 pt!
        controller.beginArranging()
        controller.beginArranging()
        #expect(await wait { controller.everyZoneShown })
        for control in [ControlItem.hiddenDivider, .hiddenFiller, .hiddenExtension] {
            #expect(bar.item(control)?.windowWidthsSeen.allSatisfy { $0 == 1 } == true)
        }
        for control in ControlItem.zoneControls {
            #expect(bar.item(control)?.isTrimmed == true)
            #expect(bar.item(control)?.frame.width == 1)
        }

        // Selective untrim during arranging untrims ONLY the requested items (`hiddenFiller` & `hiddenExtension` stay 1 pt).
        controller.setUntrimmedControls([.alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider])
        #expect(!controller.everyZoneShown)
        #expect(bar.item(.hiddenDivider)?.isTrimmed == false)
        #expect(bar.item(.hiddenDivider)?.frame.width == 17)
        #expect(bar.item(.hiddenFiller)?.isTrimmed == true)
        #expect(bar.item(.hiddenFiller)?.frame.width == 1)
        #expect(bar.item(.hiddenExtension)?.isTrimmed == true)
        #expect(bar.item(.hiddenExtension)?.frame.width == 1)
        #expect(await wait { controller.everyZoneShown })

        // First `endArranging()` keeps active untrim while nested hold remains.
        controller.endArranging()
        #expect(bar.item(.hiddenDivider)?.isTrimmed == false)

        // Second `endArranging()` clears `untrimmedControls`, collapses Always hidden back to `chosen` (`hiddenShown`),
        // and retrims `hiddenDivider` to 1 pt!
        controller.endArranging()
        #expect(
            await wait {
                controller.visibility.isShown(.hidden) && !controller.visibility.isShown(.alwaysHidden)
                    && !controller.isChanging
            })
        #expect(bar.item(.hiddenDivider)?.isTrimmed == true)
        #expect(bar.item(.hiddenDivider)?.frame.width == 1)

        // Refused collapse (`problem == .outOfOrder`) + `ControlRepair` untrim: `endArranging()` still retrims all 5 to 1 pt!
        if let alwaysHidden = bar.item(.alwaysHiddenDivider) {
            bar.move(alwaysHidden, to: 3)
        }
        controller.showEveryZone()
        #expect(await wait { controller.visibility == .allShown && !controller.isChanging })
        controller.hideItems()
        #expect(await wait { controller.isOutOfOrder && controller.visibility == .allShown && !controller.isChanging })

        controller.beginArranging()
        controller.setUntrimmedControls(ControlItem.zoneControls)
        #expect(await wait { !controller.isChanging && bar.item(.hiddenFiller)?.isTrimmed == false })
        #expect(bar.item(.hiddenFiller)?.frame.width == 16)

        controller.endArranging()
        #expect(await wait { !controller.isChanging && bar.item(.hiddenFiller)?.isTrimmed == true })
        #expect(controller.visibility == .allShown)
        #expect(bar.item(.hiddenFiller)?.frame.width == 1)

        for control in ControlItem.allCases {
            #expect(bar.item(control)?.windowWidthsSeen.contains(0) == false)
        }
    }

    @Test(
        "SPEC-005 R1.b, R1.c: unavailable trimmer stays untrimmed, and wide windows at .allShown launch disable trim once",
        .tags(.negative))
    func disablesMarginTrimWhenWindowStaysWideAtLaunch() async {
        // R1.b: trimmer unavailable.
        let unavailableBar = bar(iconX: 2097)
        unavailableBar.marginTrimmer = FakeMarginTrimmer(available: false)
        let (_, unavailableEvents) = await started(unavailableBar)
        #expect(unavailableBar.item(.hiddenDivider)?.isTrimmed == false)
        #expect(unavailableBar.item(.hiddenDivider)?.lengthValue == 1)
        #expect(unavailableBar.item(.hiddenFiller)?.isTrimmed == false)
        #expect(unavailableBar.item(.hiddenFiller)?.lengthValue == 0)
        #expect(!unavailableEvents.lines.contains("Margin trim: off (window kept its margin)"))

        // R1.c: trimmer reports available, launch stays .allShown, but windows keep 16 pt margin.
        let wideBar = bar(iconX: 2097)
        wideBar.leavesWindowsWide = true
        wideBar.marginTrimmer = FakeMarginTrimmer(available: true)
        let store = FakeSettingsStore(.zones(zonesAtQuit: .allShown))
        let (controller, _) = ZonesController.fake(bar: wideBar, store: store, displays: .both())
        let events = EventLog()
        controller.onEvent = { events.all.append($0) }
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(controller.everyZoneShown)

        #expect(
            await wait {
                events.lines.contains("Margin trim: off (window kept its margin)")
                    && wideBar.item(.hiddenFiller)?.isTrimmed == false
            })
        #expect(wideBar.item(.hiddenFiller)?.lengthValue == 0)
        #expect(wideBar.item(.hiddenExtension)?.lengthValue == 0)
        #expect(events.lines.filter { $0 == "Margin trim: off (window kept its margin)" }.count == 1)

        controller.hideItems()
        #expect(await wait { controller.visibility == .collapsed && !controller.isChanging })
        controller.showEveryZone()
        #expect(await wait { controller.visibility == .allShown && !controller.isChanging })
        #expect(wideBar.item(.hiddenFiller)?.isTrimmed == false)
        #expect(events.lines.filter { $0 == "Margin trim: off (window kept its margin)" }.count == 1)
    }
}
