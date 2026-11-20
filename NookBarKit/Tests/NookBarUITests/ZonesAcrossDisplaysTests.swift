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
        #expect(rig.controller.collapsedPair.dividerLength == 637)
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

    // MARK: - SPEC-FURL-2026-11-20-001: one uneven pair for every connected display

    /// The lengths of the always-hidden divider and extension, then the hidden divider and extension.
    private static func pairLengths(_ rig: Rig) -> [Double] {
        [ControlItem.alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenExtension].map {
            rig.bar.item($0)?.lengthValue ?? -1
        }
    }

    /// Whether the log holds none of the words P6 looks for after a display switch.
    private static func quiet(_ events: [ZoneEvent]) -> Bool {
        !events.map(\.logLine).contains { line in
            ["(safety)", "still drawn", "dropped", "(relength)"].contains { line.contains($0) }
        }
    }

    /// Toggles Hidden and waits for the change's check, the spring run to its end.
    private static func toggle(_ rig: Rig, to target: ZoneVisibility) async -> Bool {
        rig.controller.click(.toggleHidden)
        rig.finishSpring()
        return await wait { rig.controller.visibility == target && !rig.controller.isChanging }
    }

    private static func lowered(to length: Double) -> (ZoneEvent) -> Bool {
        { event in
            if case .dropped(_, let next) = event { next == length } else { false }
        }
    }

    @Test(
        "R2, review F4: with the extension set aside and the divider out of view, the line names the divider's length")
    func setAsideExtensionNamesTheOtherItem() {
        func frame(_ x: Double, _ width: Double, drawn: Bool = true) -> ControlFrame {
            ControlFrame(frame: ScreenRect(x: x, y: 1408, width: width, height: 33), drawn: drawn)
        }
        // The extension long after the widest width's lowerings: kept at its old place over the icon, the divider not
        // drawn.
        let frames: [ControlItem: ControlFrame] = [
            .hiddenDivider: frame(3494, 589, drawn: false), .hiddenExtension: frame(3519, 653), .icon: frame(3535, 40),
        ]
        let event = ZonesController.collapsedEvent(
            frames: frames, lengths: [.hiddenDivider: 573, .hiddenExtension: 637], setAside: .hiddenExtension)
        #expect(
            event == .collapsed(rightAgainstIcon: false, leftOutOfView: true, length: 573, setAside: .hiddenExtension))
    }

    @Test("R1.a: with the LG and the built-in display, each zone collapses at 1080 and 637 pt and hides on both bars")
    func unevenPairHidesOnBothBars() async {
        let rig = Rig(zonesAtQuit: .collapsed, displays: .both())
        await rig.start()
        #expect(Self.pairLengths(rig) == [1080, 637, 1080, 637])
        #expect(rig.bar.hides(.hidden, on: .lg))
        #expect(rig.bar.hides(.hidden, on: .builtIn))
        #expect(rig.events.all.contains(.collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 637)))
        #expect(Self.quiet(rig.events.all))
    }

    @Test("R1.b, R2.a, R2.g: with the built-in display in use, the pair stays, both dividers set aside, none lowered")
    func builtInInUseKeepsThePair() async {
        let rig = Rig(zonesAtQuit: .collapsed, displays: .both(icon: ZoneDisplays.b))
        rig.bar.moveWindows(to: .builtIn)
        await rig.start()
        #expect(Self.pairLengths(rig) == [1080, 637, 1080, 637])
        #expect(rig.controller.problem == nil)
        #expect(!rig.events.all.contains(where: Self.isDropped))
        #expect(!Self.causes(rig.events.all).contains(.relength))
        #expect(
            rig.events.all.contains(
                .collapsed(rightAgainstIcon: false, leftOutOfView: true, length: 637, setAside: .hiddenDivider)))
        #expect(rig.bar.hides(.hidden, on: .lg))
        #expect(rig.bar.hides(.hidden, on: .builtIn))
        #expect(Self.quiet(rig.events.all))
    }

    @Test("R1.c: with Hidden shown and Always hidden collapsed, the always-hidden pair is 1080 and 637 pt")
    func alwaysHiddenPairWhileHiddenShows() async {
        let rig = Rig(zonesAtQuit: Self.hiddenShown, displays: .both())
        await rig.start()
        rig.controller.noteReading(ZoneReadings.withAlwaysHiddenItem)
        #expect(await rig.settled())
        #expect(Array(Self.pairLengths(rig)[0...1]) == [1080, 637])
        #expect(rig.bar.hides(.alwaysHidden, on: .lg))
        #expect(rig.bar.hides(.alwaysHidden, on: .builtIn))
    }

    @Test("R4.a: switching the display in use sets no length, and P6's words never come up in the log")
    func switchingDisplaysChangesNoLength() async {
        let displays = ZoneDisplays.both()
        let rig = Rig(zonesAtQuit: .collapsed, displays: displays)
        await rig.start()
        let before = rig.events.all.count
        for (geometry, key) in [(FakeMenuBar.Geometry.builtIn, ZoneDisplays.b), (.lg, ZoneDisplays.a)] {
            displays.icon = key
            rig.bar.moveWindows(to: geometry)
            try? await Task.sleep(for: .milliseconds(50))
            #expect(await rig.settled())
            #expect(Self.pairLengths(rig) == [1080, 637, 1080, 637])
            for _ in 0..<3 {
                #expect(await Self.toggle(rig, to: Self.hiddenShown))
                #expect(await Self.toggle(rig, to: .collapsed))
                #expect(rig.bar.hides(.hidden, on: .lg))
                #expect(rig.bar.hides(.hidden, on: .builtIn))
            }
        }
        let after = rig.events(after: before)
        #expect(!Self.causes(after).contains(.relength))
        #expect(!Self.causes(after).contains(.safety))
        #expect(Self.quiet(after))
        #expect(rig.controller.problem == nil)
    }

    @Test("R3.c: collapses with the divider set aside on the built-in bar never lower or run out", .tags(.negative))
    func setAsideNeverLowers() async {
        let rig = Rig(zonesAtQuit: .collapsed, displays: .both(icon: ZoneDisplays.b))
        rig.bar.moveWindows(to: .builtIn)
        await rig.start()
        for _ in 0..<6 {
            #expect(await Self.toggle(rig, to: Self.hiddenShown))
            #expect(await Self.toggle(rig, to: .collapsed))
        }
        #expect(rig.bar.item(.hiddenDivider)?.lengthValue == 1080)
        #expect(!rig.events.all.contains(where: Self.isDropped))
        #expect(rig.controller.problem == nil)
    }

    @Test("R3.a: a real drop on the LG lowers the divider's length, not the extension's")
    func realDropOnTheWidestLowersTheDivider() async {
        let rig = Rig(zonesAtQuit: .allShown, displays: .both())
        await rig.start()
        rig.bar.cap = 1000
        rig.controller.click(.toggleHidden)
        rig.finishSpring()
        #expect(await Self.wait { rig.events.all.contains(where: Self.lowered(to: 972)) })
        #expect(await Self.wait { rig.bar.item(.hiddenDivider)?.lengthValue == 972 })
        #expect(rig.bar.item(.hiddenExtension)?.lengthValue == 637)
    }

    @Test("R3.b: a real drop on the built-in bar lowers the extension's length, not the divider's")
    func realDropOnTheNarrowestLowersTheExtension() async {
        let rig = Rig(zonesAtQuit: .allShown, displays: .both(icon: ZoneDisplays.b))
        rig.bar.moveWindows(to: .builtIn)
        await rig.start()
        rig.bar.cap = 600
        rig.controller.click(.toggleHidden)
        rig.finishSpring()
        #expect(await Self.wait { rig.events.all.contains(where: Self.lowered(to: 573)) })
        #expect(await Self.wait { rig.bar.item(.hiddenExtension)?.lengthValue == 573 })
        #expect(rig.bar.item(.hiddenDivider)?.lengthValue == 1080)
    }

    @Test("R4.b, R4.c: connecting the built-in display makes the pair uneven; unplugging the LG makes it 637 pt")
    func displaySetChanges() async {
        let displays = ZoneDisplays([ZoneDisplays.mainA])
        let rig = Rig(zonesAtQuit: .collapsed, displays: displays)
        await rig.start()
        #expect(Self.pairLengths(rig) == [1080, 1080, 1080, 1080])
        displays.connected = [ZoneDisplays.mainA, ZoneDisplays.builtInB]
        rig.controller.displaysChanged()
        rig.finishSpring()
        #expect(await Self.wait { rig.bar.item(.hiddenExtension)?.lengthValue == 637 })
        #expect(await rig.settled())
        #expect(Self.pairLengths(rig) == [1080, 637, 1080, 637])
        let before = rig.events.all.count
        displays.connected = [ZoneDisplays.builtInB]
        displays.icon = ZoneDisplays.b
        rig.bar.moveWindows(to: .builtIn)
        rig.controller.displaysChanged()
        rig.finishSpring()
        #expect(await Self.wait { rig.bar.item(.hiddenDivider)?.lengthValue == 637 })
        #expect(await rig.settled())
        #expect(Self.pairLengths(rig) == [637, 637, 637, 637])
        #expect(!Self.causes(rig.events(after: before)).contains(.safety))
        #expect(rig.controller.visibility == .collapsed)
    }

    @Test("R4.d: a display connected while a change runs gets its pair at that change's check")
    func displayChangeDuringAChange() async {
        let displays = ZoneDisplays([ZoneDisplays.mainA])
        let rig = Rig(zonesAtQuit: .collapsed, displays: displays)
        await rig.start()
        rig.controller.click(.toggleHidden)
        #expect(rig.controller.isChanging)
        displays.connected = [ZoneDisplays.mainA, ZoneDisplays.builtInB]
        rig.controller.displaysChanged()
        rig.finishSpring()
        #expect(
            await Self.wait {
                rig.bar.item(.alwaysHiddenExtension)?.lengthValue == 637 && !rig.controller.isChanging
            })
        #expect(rig.controller.visibility == Self.hiddenShown)
    }
}
