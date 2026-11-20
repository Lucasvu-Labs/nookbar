import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// NookBar's zones while macOS moves NookBar's windows between two displays' menu bars with no display change, as on
/// 2026-11-19 with the 2560 pt LG and the 1512 pt built-in display (finding 37), and the zones NookBar showed for a
/// problem that went away on its own (SPEC-FURL-2026-11-19-003).
@Suite("Zones across displays")
struct ZonesAcrossDisplaysTests {
    typealias Rig = ZonesWhileBarMovesTests.Rig

    private static var hiddenShown: ZoneVisibility {
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        return visibility
    }

    private static func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private static func causes(_ events: [ZoneEvent]) -> [ZonesController.Cause] {
        events.compactMap { event in
            if case .changed(_, let cause, _, _, _, _) = event { cause } else { nil }
        }
    }

    private static func isDropped(_ event: ZoneEvent) -> Bool {
        if case .dropped = event { true } else { false }
    }

    // MARK: - R1: the lengths follow the display NookBar's windows are on

    @Test("R1.a: the built-in display's 637 pt pair landing on the LG's bar gets 1080 pt and hides its items")
    func shortPairOnTheWideBar() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        rig.bar.moveWindows(to: .builtIn)
        await rig.start()
        #expect(rig.bar.item(.hiddenExtension)?.lengthValue == 637)
        let before = rig.events.all.count
        rig.bar.moveWindows(to: .lg)
        #expect(await Self.wait { rig.bar.item(.hiddenExtension)?.lengthValue == 1080 })
        #expect(await rig.settled())
        let after = rig.events(after: before)
        #expect(Self.causes(after) == [.relength])
        #expect(after.contains(.collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 1080)))
        // INV2: the same zones; INV1: no item turned off or on.
        #expect(rig.controller.visibility == .collapsed)
        #expect(rig.bar.items.allSatisfy { $0.visibilitySets == 0 })
    }

    @Test("R1.b: the LG's 1080 pt pair landing on the built-in bar, read out of order, gets 637 pt and no safety show")
    func longPairOnTheNarrowBar() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        #expect(rig.bar.item(.hiddenExtension)?.lengthValue == 1080)
        let before = rig.events.all.count
        rig.bar.misplacesAbove = 900
        rig.bar.moveWindows(to: .builtIn)
        #expect(await Self.wait { rig.bar.item(.hiddenExtension)?.lengthValue == 637 })
        #expect(await rig.settled())
        try? await Task.sleep(for: .milliseconds(50))
        let after = rig.events(after: before)
        #expect(!Self.causes(after).contains(.safety))
        #expect(!after.contains(.problem(.outOfOrder)))
        #expect(rig.controller.problem == nil)
        #expect(rig.controller.visibility == .collapsed)
    }

    @Test("R1.c: NookBar's windows moved on one display set no lengths again", .tags(.negative))
    func movesOnOneDisplay() async throws {
        let rig = Rig(zonesAtQuit: .allShown)
        await rig.start()
        let before = rig.events.all.count
        let alwaysHiddenDivider = try #require(rig.bar.item(.alwaysHiddenDivider))
        rig.bar.move(alwaysHiddenDivider, to: 3)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        #expect(!Self.causes(rig.events(after: before)).contains(.relength))
    }

    @Test("R1.d: a width that changes after every setting is followed 3 times in a row, then judged", .tags(.negative))
    func flappingWidth() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        let before = rig.events.all.count
        rig.bar.flipsWidthOnPlace = (.lg, .builtIn)
        rig.bar.moveWindows(to: .builtIn)
        #expect(await Self.wait(seconds: 3) { rig.controller.relengthsInARow == 3 && !rig.controller.isChanging })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(Self.causes(rig.events(after: before)).filter { $0 == .relength }.count == 3)
        #expect(!rig.controller.isChanging)
    }

    @Test(
        "R5.a of SPEC-FURL-2026-11-19-005: a collapse clicked while the windows still move from the built-in bar to the LG's waits for a second look, then hides with 1080 pt",
        .tags(.negative))
    func collapseWhileTheWindowsMoveToTheLG() async throws {
        let rig = Rig(zonesAtQuit: Self.hiddenShown)
        rig.bar.moveWindows(to: .builtIn)
        await rig.start()
        rig.controller.noteReading(ZoneReadings.withoutAlwaysHiddenItem)
        #expect(await rig.settled())
        #expect(rig.controller.alwaysHiddenIsEmpty)
        // Hidden shown with Always hidden empty takes the same lengths on both widths: the move sets none (13:39:42).
        let before = rig.events.all.count
        rig.bar.moveWindows(to: .lg)
        let divider = try #require(rig.bar.item(.alwaysHiddenDivider)).frame.minX
        rig.bar.slide(.alwaysHiddenDivider, toX: divider - 45)
        rig.controller.click(.toggleHidden)
        #expect(!rig.events(after: before).contains(.problem(.outOfOrder)))
        #expect(await Self.wait { rig.controller.visibility == .collapsed })
        #expect(await rig.settled())
        let after = rig.events(after: before)
        #expect(Self.causes(after) == [.click])
        #expect(after.contains(.collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 1080)))
        #expect(rig.controller.problem == nil)
    }

    @Test("R1.e: with every zone shown, NookBar's windows moving to another width change nothing", .tags(.negative))
    func everyZoneShownOnAnotherWidth() async throws {
        let rig = Rig(zonesAtQuit: .allShown)
        await rig.start()
        let before = rig.events.all.count
        rig.bar.moveWindows(to: .builtIn)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(Self.causes(rig.events(after: before)).isEmpty)
        #expect(rig.controller.visibility == .allShown)
    }

    // MARK: - R2: a drop lowers the length of the width it was set for

    @Test("R2.a: a drop of the LG's 1080 pt on the built-in bar lowers nothing and gets 637 pt")
    func dropAfterTheMove() async throws {
        let rig = Rig(zonesAtQuit: .allShown)
        await rig.start()
        let before = rig.events.all.count
        rig.controller.click(.toggleHidden)
        // The collapse set 1080 pt for the LG; macOS moves the windows to the built-in bar before its check.
        rig.bar.moveWindows(to: .builtIn)
        rig.finishSpring()
        #expect(await Self.wait { rig.bar.item(.hiddenExtension)?.lengthValue == 637 })
        #expect(await rig.settled())
        #expect(!rig.events(after: before).contains(where: Self.isDropped))
        #expect(rig.controller.collapsedLength == 637)
    }

    @Test("R2.b: a drop on the display the length was set for lowers it as before", .tags(.negative))
    func dropOnTheSameDisplay() async throws {
        let rig = Rig(zonesAtQuit: .allShown)
        await rig.start()
        let before = rig.events.all.count
        rig.bar.cap = 1000
        rig.controller.click(.toggleHidden)
        rig.finishSpring()
        #expect(
            await Self.wait {
                rig.events(after: before).contains { event in
                    if case .dropped(_, next: 972) = event { true } else { false }
                }
            })
    }

    // MARK: - R3: the zones go back to the user's choice once NookBar's items are right again

    @Test("R3.a: every zone shown for an item turned off goes back to the user's choice once it is on again")
    func recoveredFromAMissingItem() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        let hiddenExtension = try #require(rig.bar.item(.hiddenExtension))
        hiddenExtension.visibleValue = false
        rig.bar.layout()
        #expect(await Self.wait { rig.controller.visibility == .allShown && !rig.controller.isChanging })
        let before = rig.events.all.count
        hiddenExtension.visibleValue = true
        rig.bar.layout()
        #expect(await Self.wait { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        #expect(Self.causes(rig.events(after: before)) == [.recovered])
        #expect(rig.controller.problem == nil)
    }

    @Test("R3.b: while a run of arranging holds the zones, the run takes them back, not a recovery", .tags(.negative))
    func arrangingTakesThemBack() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        let hiddenExtension = try #require(rig.bar.item(.hiddenExtension))
        hiddenExtension.visibleValue = false
        rig.bar.layout()
        #expect(await Self.wait { rig.controller.visibility == .allShown && !rig.controller.isChanging })
        let before = rig.events.all.count
        rig.controller.beginArranging()
        hiddenExtension.visibleValue = true
        rig.bar.layout()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.controller.visibility == .allShown)
        rig.controller.endArranging()
        rig.finishSpring()
        #expect(await Self.wait { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        #expect(!Self.causes(rig.events(after: before)).contains(.recovered))
    }

    @Test("R3.c: after an unclean session, every zone stays shown when an item is on again", .tags(.negative))
    func uncleanStartKeepsEveryZoneShown() async throws {
        let bar = FakeMenuBar()
        let (controller, _) = ZonesController.fake(
            bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .collapsed)), uncleanStart: true)
        let events = ZonesControllerTests.EventLog()
        controller.onEvent = { events.all.append($0) }
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(await Self.wait { controller.visibility == .allShown && !controller.isChanging })
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        hiddenExtension.visibleValue = false
        bar.layout()
        #expect(await Self.wait { controller.problem != nil })
        hiddenExtension.visibleValue = true
        bar.layout()
        #expect(await Self.wait { controller.problem == nil && !controller.isChanging })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        #expect(!Self.causes(events.all).contains(.recovered))
    }

    @Test(
        "R3.d: one recovery per episode; a second problem keeps every zone shown and reads the bar as HIDE-23 does",
        .tags(.negative))
    func oneRecoveryPerEpisode() async throws {
        let rig = Rig(zonesAtQuit: .collapsed)
        await rig.start()
        var asks = 0
        rig.controller.onEveryZoneShown = { asks += 1 }
        let hiddenExtension = try #require(rig.bar.item(.hiddenExtension))
        hiddenExtension.visibleValue = false
        rig.bar.layout()
        #expect(await Self.wait { rig.controller.visibility == .allShown && !rig.controller.isChanging })
        hiddenExtension.visibleValue = true
        rig.bar.layout()
        #expect(await Self.wait { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        // The same thing again, with no change of the user's between.
        hiddenExtension.visibleValue = false
        rig.bar.layout()
        #expect(await Self.wait { rig.controller.visibility == .allShown && !rig.controller.isChanging })
        hiddenExtension.visibleValue = true
        rig.bar.layout()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.controller.visibility == .allShown)
        // Out of order with every zone shown: the reading is asked as before.
        let alwaysHiddenDivider = try #require(rig.bar.item(.alwaysHiddenDivider))
        rig.bar.move(alwaysHiddenDivider, to: 3)
        #expect(await Self.wait { rig.controller.problem == .outOfOrder })
        #expect(await Self.wait { asks == 1 })
        #expect(Self.causes(rig.events.all).filter { $0 == .recovered }.count == 1)
    }

    @Test(
        "R3.f: a recovery waits while a menu is open or the pointer is in the menu bar, as an auto-collapse does (review F27)",
        .tags(.negative))
    func recoveryWaitsForTheMenu() async throws {
        let bar = FakeMenuBar()
        let windows = FakeMenuBarWindows()
        let pointer = FakePointer()
        let (controller, _) = ZonesController.fake(
            bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .collapsed)), windows: windows, pointer: pointer)
        let events = ZonesControllerTests.EventLog()
        controller.onEvent = { events.all.append($0) }
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(await Self.wait { controller.visibility == .collapsed && !controller.isChanging })
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        hiddenExtension.visibleValue = false
        bar.layout()
        #expect(await Self.wait { controller.visibility == .allShown && !controller.isChanging })
        windows.isMenuOpen = true
        hiddenExtension.visibleValue = true
        bar.layout()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(controller.visibility == .allShown)
        windows.isMenuOpen = false
        pointer.inMenuBar = true
        try? await Task.sleep(for: .milliseconds(100))
        #expect(controller.visibility == .allShown)
        pointer.inMenuBar = false
        #expect(await Self.wait { controller.visibility == .collapsed })
        #expect(Self.causes(events.all).filter { $0 == .recovered }.count == 1)
    }

    @Test("R3.e: Hidden the user opened, shown with every zone for a problem, goes back and collapses after the delay")
    func recoveredZoneCollapsesOnItsOwn() async throws {
        let bar = FakeMenuBar()
        let pointer = FakePointer()
        pointer.inMenuBar = true
        let (controller, _) = ZonesController.fake(
            bar: bar, store: FakeSettingsStore(.zones(zonesAtQuit: .collapsed, autoCollapse: true)), pointer: pointer)
        let events = ZonesControllerTests.EventLog()
        controller.onEvent = { events.all.append($0) }
        await controller.start()
        controller.noteLaunchScanEnded()
        #expect(await Self.wait { controller.visibility == .collapsed && !controller.isChanging })
        controller.click(.toggleHidden)
        #expect(await Self.wait { controller.visibility == Self.hiddenShown && !controller.isChanging })
        let hiddenExtension = try #require(bar.item(.hiddenExtension))
        hiddenExtension.visibleValue = false
        bar.layout()
        #expect(await Self.wait { controller.visibility == .allShown && !controller.isChanging })
        let before = events.all.count
        hiddenExtension.visibleValue = true
        bar.layout()
        // R3.f: the recovery waits while the pointer is in the menu bar.
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.visibility == .allShown)
        pointer.inMenuBar = false
        #expect(await Self.wait { controller.visibility == .collapsed })
        let after = Array(events.all.dropFirst(before))
        #expect(Self.causes(after) == [.recovered, .autoCollapse])
        // Only Hidden, the zone the user opened, came back before it collapsed on its own.
        #expect(
            after.contains { event in
                if case .changed(let visibility, .recovered, _, _, _, _) = event {
                    visibility == Self.hiddenShown
                } else {
                    false
                }
            })
    }
}
