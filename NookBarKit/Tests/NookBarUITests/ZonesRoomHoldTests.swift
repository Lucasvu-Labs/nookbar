import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Hidden held shown on the display NookBar's windows are on while it has room for every Visible and Hidden item, and
/// back to the user's choice on one without, as with the 2560 pt LG and the 1512 pt built-in display with its notch
/// (R1, R3, R7 of SPEC-FURL-2026-11-20-003, ADR-FURL-2026-11-25-002).
@Suite("Zones: Hidden held where it fits")
struct ZonesRoomHoldTests {
    typealias Rig = ZonesWhileBarMovesTests.Rig

    private static var hiddenShown: ZoneVisibility {
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        return visibility
    }

    private static let lg = DisplayPosition(index: 1, count: 2)
    private static let builtIn = DisplayPosition(index: 2, count: 2)

    /// Waits up to `seconds` for `condition`, stepping the spring of any change that runs meanwhile.
    private static func wait(_ rig: Rig, seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            rig.finishSpring()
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

    private static func changes(_ events: [ZoneEvent]) -> [(ZoneVisibility, ZonesController.Cause)] {
        events.compactMap { event in
            if case .changed(let visibility, let cause, _, _, _, _) = event { (visibility, cause) } else { nil }
        }
    }

    /// The room answers a test gives, as the runtime's `SecondaryBarController.roomAnswer(on:)` does: a full reading's
    /// answer for the displays `fits` names, else the notch's. `gate`, when set, holds every answer until it opens.
    final class Room {
        var fits: [DisplayKey: Bool] = [:]
        var gate: Gate?
        private(set) var asked = 0

        func answer(_ key: DisplayKey?, on displays: ZoneDisplays) async -> RoomAnswer? {
            asked += 1
            if let gate {
                await gate.wait()
            }
            guard let key, let display = displays.connected.first(where: { $0.key == key }) else { return nil }
            return RoomCheck.answer(fits: fits[key], on: display)
        }
    }

    /// Holds whatever waits on it while it is closed, until the test opens it.
    final class Gate {
        private var isOpen: Bool
        private var waiting: [CheckedContinuation<Void, Never>] = []

        init(open: Bool = false) {
            isOpen = open
        }

        func wait() async {
            guard !isOpen else { return }
            await withCheckedContinuation { waiting.append($0) }
        }

        func close() {
            isOpen = false
        }

        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    /// A rig on the LG and the built-in display, NookBar's windows on `display`, Hidden held where it fits, and the room
    /// answered by `room` as the runtime answers it (review F1 of SPEC-FURL-2026-11-20-003).
    private static func rig(
        on display: DisplayKey = ZoneDisplays.a, autoCollapse: Bool = false, pointer: FakePointer = FakePointer(),
        collapseAfterLaunch: Bool = false, room: Room = Room()
    ) -> (Rig, ZoneDisplays) {
        let displays = ZoneDisplays.both(icon: display)
        let rig = Rig(
            zonesAtQuit: .collapsed, displays: displays, showsHiddenWithRoom: true, autoCollapse: autoCollapse,
            pointer: pointer, collapseAfterLaunch: collapseAfterLaunch)
        rig.controller.answersRoom = { key in await room.answer(key, on: displays) }
        if display == ZoneDisplays.b {
            rig.bar.moveWindows(to: .builtIn)
        }
        return (rig, displays)
    }

    /// Moves NookBar's windows to the built-in display's menu bar (B) or back to the LG's (A), as Control Center does
    /// when the other display's menu bar becomes the active one (finding 37).
    private static func move(_ rig: Rig, _ displays: ZoneDisplays, to key: DisplayKey) {
        displays.icon = key
        rig.bar.moveWindows(to: key == ZoneDisplays.b ? .builtIn : .lg)
    }

    // MARK: - R1: Hidden held where it fits

    @Test("R1.a: on the LG with no reading, the restore shows Hidden, held, and the saved zones stay collapsed")
    func restoreHoldsOnTheLG() async {
        let (rig, _) = Self.rig()
        await rig.start()
        #expect(rig.controller.visibility == Self.hiddenShown)
        #expect(rig.events.all.contains(.restored(.collapsed)))
        #expect(rig.events.all.contains(.room(hold: true, display: Self.lg, basis: .noNotch)))
        #expect(Self.changes(rig.events.all).contains { $0.0 == Self.hiddenShown && $0.1 == .restore })
        rig.controller.saveState()
        #expect(rig.store.settings.menuBar.zonesAtQuit == .collapsed)
        #expect(rig.store.settings.menuBar.displays.record(for: ZoneDisplays.a)?.zones != Self.hiddenShown)
    }

    @Test("R1.a: on the built-in display with no reading, the restore collapses every zone as saved", .tags(.negative))
    func restoreOnTheBuiltInDisplay() async {
        let (rig, _) = Self.rig(on: ZoneDisplays.b)
        await rig.start()
        #expect(rig.controller.visibility == .collapsed)
        #expect(!rig.events.all.contains { if case .room = $0 { true } else { false } })
    }

    @Test("R1.b, R7.a: held on the LG, the windows read on the built-in display collapse Hidden for the room")
    func builtInCollapses() async {
        let (rig, displays) = Self.rig()
        await rig.start()
        #expect(rig.controller.visibility == Self.hiddenShown)
        let before = rig.events.all.count
        Self.move(rig, displays, to: ZoneDisplays.b)
        #expect(await Self.wait(rig) { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        let after = rig.events(after: before)
        #expect(Self.causes(after).contains(.room))
        #expect(!Self.causes(after).contains(.safety))
        #expect(after.contains(.room(hold: false, display: Self.builtIn, basis: .notch)))
        // SPEC-FURL-2026-11-22-002: the two displays' spanning pair, whichever display holds the windows.
        #expect(rig.bar.item(.hiddenDivider)?.lengthValue == 1200)
        #expect(rig.bar.item(.hiddenExtension)?.lengthValue == 700)
    }

    @Test("R1.c: collapsed for the room on the built-in display, the windows back on the LG show Hidden for the room")
    func lgShowsAgain() async {
        let (rig, displays) = Self.rig()
        await rig.start()
        Self.move(rig, displays, to: ZoneDisplays.b)
        #expect(await Self.wait(rig) { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        let before = rig.events.all.count
        Self.move(rig, displays, to: ZoneDisplays.a)
        #expect(await Self.wait(rig) { rig.controller.visibility == Self.hiddenShown && !rig.controller.isChanging })
        let after = rig.events(after: before)
        #expect(Self.changes(after).contains { $0.0 == Self.hiddenShown && $0.1 == .room })
        #expect(after.contains(.room(hold: true, display: Self.lg, basis: .noNotch)))
    }

    @Test("R1.d: held on the LG, Always hidden opened with an Option-click collapses on its own, and Hidden stays")
    func optionClickKeepsTheHold() async {
        let (rig, _) = Self.rig(autoCollapse: true)
        await rig.start()
        #expect(rig.controller.visibility == Self.hiddenShown)
        rig.controller.click(.toggleAlwaysHidden)
        #expect(await Self.wait(rig) { rig.controller.visibility == .allShown })
        #expect(await Self.wait(rig, seconds: 3) { !rig.controller.visibility.isShown(.alwaysHidden) })
        #expect(await Self.wait(rig) { !rig.controller.isChanging })
        #expect(rig.controller.visibility == Self.hiddenShown)
    }

    @Test("R1.e: held on the LG, unplugging the built-in display keeps Hidden shown, never collapsed in between")
    func unplugKeepsTheHold() async {
        let (rig, displays) = Self.rig()
        await rig.start()
        let before = rig.events.all.count
        displays.connected = [ZoneDisplays.mainA]
        rig.controller.displaysChanged()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(await Self.wait(rig) { !rig.controller.isChanging })
        #expect(rig.controller.visibility == Self.hiddenShown)
        #expect(!Self.changes(rig.events(after: before)).contains { !$0.0.isShown(.hidden) })
    }

    // MARK: - R1, R2: a full reading's answer (review F1)

    @Test("R1, R2.a: held on the LG, a full reading with no room there collapses Hidden for the room")
    func readingWithNoRoomOnTheLG() async {
        let room = Room()
        let (rig, _) = Self.rig(room: room)
        await rig.start()
        #expect(rig.controller.visibility == Self.hiddenShown)
        let before = rig.events.all.count
        room.fits[ZoneDisplays.a] = false
        rig.controller.noteReading(BarFixture.reading(), mainMenuBarOnScreen: true)
        #expect(await Self.wait(rig) { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        let after = rig.events(after: before)
        #expect(Self.changes(after).contains { $0.0 == .collapsed && $0.1 == .room })
        #expect(after.contains(.room(hold: false, display: Self.lg, basis: .reading)))
    }

    @Test("R1, R2.b: on the built-in display, a full reading with room there shows Hidden for the room")
    func readingWithRoomOnTheBuiltInDisplay() async {
        let room = Room()
        let (rig, _) = Self.rig(on: ZoneDisplays.b, room: room)
        await rig.start()
        #expect(rig.controller.visibility == .collapsed)
        let before = rig.events.all.count
        room.fits[ZoneDisplays.b] = true
        rig.controller.noteReading(BarFixture.reading(), mainMenuBarOnScreen: true)
        #expect(await Self.wait(rig) { rig.controller.visibility == Self.hiddenShown && !rig.controller.isChanging })
        let after = rig.events(after: before)
        #expect(Self.changes(after).contains { $0.0 == Self.hiddenShown && $0.1 == .room })
        #expect(after.contains(.room(hold: true, display: Self.builtIn, basis: .reading)))
    }

    @Test("R1: an answer that comes while a change runs moves the zones only after that change's check")
    func answerDuringAChange() async {
        let room = Room()
        let gate = Gate()
        room.gate = gate
        room.fits[ZoneDisplays.a] = false
        // The settle of each change waits while this gate is closed, so the restore's change runs as long as the test
        // wants (review F6).
        let settle = Gate(open: true)
        let displays = ZoneDisplays.both(icon: ZoneDisplays.a)
        let rig = Rig(
            zonesAtQuit: .collapsed, settleTime: .milliseconds(300), displays: displays, showsHiddenWithRoom: true,
            pause: { duration in
                if duration == .milliseconds(300) {
                    await settle.wait()
                }
            })
        rig.controller.answersRoom = { key in await room.answer(key, on: displays) }
        await rig.controller.start()
        settle.close()
        rig.controller.noteLaunchScanEnded()
        // The restore holds Hidden from the notch's answer, and its change runs until the settle opens.
        #expect(await Self.wait(rig) { rig.controller.isChanging && room.asked > 0 })
        #expect(rig.controller.visibility == Self.hiddenShown)
        gate.open()
        #expect(await Self.wait(rig) { rig.events.all.contains(.room(hold: false, display: Self.lg, basis: .reading)) })
        #expect(rig.controller.isChanging)
        #expect(rig.controller.visibility == Self.hiddenShown)
        settle.open()
        #expect(await Self.wait(rig) { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        let changes = Self.changes(rig.events.all)
        let restore = changes.firstIndex { $0.1 == .restore }
        let roomChange = changes.firstIndex { $0.0 == .collapsed && $0.1 == .room }
        #expect(restore != nil && roomChange != nil && restore! < roomChange!)
    }

    // MARK: - R3: the user's choice wins

    @Test(
        "R3.a: held on the LG, a click collapses Hidden, which stays so there, even after a full reading",
        .tags(.negative))
    func clickWins() async {
        let room = Room()
        room.fits = [ZoneDisplays.a: true, ZoneDisplays.b: false]
        let (rig, displays) = Self.rig(room: room)
        await rig.start()
        #expect(rig.controller.visibility == Self.hiddenShown)
        rig.controller.click(.toggleHidden)
        #expect(await Self.wait(rig) { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        rig.controller.noteReading(BarFixture.reading(), mainMenuBarOnScreen: true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await Self.wait(rig) { !rig.controller.isChanging })
        #expect(rig.controller.visibility == .collapsed)
        // The next display the windows go to is judged again, and so is the LG after it.
        Self.move(rig, displays, to: ZoneDisplays.b)
        #expect(await Self.wait(rig) { !rig.controller.isChanging })
        Self.move(rig, displays, to: ZoneDisplays.a)
        #expect(await Self.wait(rig) { rig.controller.visibility == Self.hiddenShown && !rig.controller.isChanging })
    }

    @Test(
        "R3.f: after a click collapsed Hidden on the LG and another opened it, auto-collapse collapses it",
        .tags(.negative))
    func reopenedHiddenCollapsesOnItsOwn() async {
        let (rig, _) = Self.rig(autoCollapse: true)
        await rig.start()
        #expect(rig.controller.visibility == Self.hiddenShown)
        rig.controller.click(.toggleHidden)
        #expect(await Self.wait(rig) { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        let before = rig.events.all.count
        rig.controller.click(.toggleHidden)
        #expect(await Self.wait(rig) { rig.controller.visibility == Self.hiddenShown })
        #expect(
            await Self.wait(rig, seconds: 3) { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        #expect(
            Self.changes(rig.events(after: before)).last.map { $0.0 == .collapsed && $0.1 == .autoCollapse } == true)
    }

    @Test(
        "R3.g: held on the LG with Always hidden open, an Option-click collapses Always hidden alone, and the hold stays"
    )
    func optionClickCollapsingAlwaysHidden() async {
        let room = Room()
        room.fits = [ZoneDisplays.a: true]
        let (rig, _) = Self.rig(room: room)
        await rig.start()
        rig.controller.click(.toggleAlwaysHidden)
        #expect(await Self.wait(rig) { rig.controller.visibility == .allShown && !rig.controller.isChanging })
        rig.controller.click(.toggleAlwaysHidden)
        #expect(await Self.wait(rig) { rig.controller.visibility == Self.hiddenShown && !rig.controller.isChanging })
        // The user chose nothing about Hidden there: a full reading still asks for the room, and Hidden stays held.
        let before = room.asked
        rig.controller.noteReading(BarFixture.reading(), mainMenuBarOnScreen: true)
        #expect(await Self.wait(rig) { room.asked > before })
        #expect(await Self.wait(rig) { !rig.controller.isChanging })
        #expect(rig.controller.visibility == Self.hiddenShown)
    }

    /// Starts on the built-in display, where nothing holds Hidden, then turns the hidden extension off once NookBar's
    /// windows sit on the LG's bar but before NookBar takes the LG for the display in use, so that a problem stands when a
    /// check next reads the items in order on the LG. On the built-in display's fake bar an item turned off moves nothing.
    private static func problemOnTheWayToTheLG(_ rig: Rig) async throws -> FakeStatusItem {
        await rig.start()
        #expect(rig.controller.visibility == .collapsed)
        rig.bar.moveWindows(to: .lg)
        #expect(await Self.wait(rig) { !rig.controller.isChanging })
        let hiddenExtension = try #require(rig.bar.item(.hiddenExtension))
        hiddenExtension.visibleValue = false
        rig.bar.layout()
        #expect(await Self.wait(rig) { rig.controller.visibility == .allShown && !rig.controller.isChanging })
        return hiddenExtension
    }

    @Test(
        "R3.b: with a problem, the windows reading in order on the LG go back with the hold, with no change for the room",
        .tags(.negative))
    func recoveryTakesTheHold() async throws {
        let (rig, displays) = Self.rig(on: ZoneDisplays.b)
        let hiddenExtension = try await Self.problemOnTheWayToTheLG(rig)
        let before = rig.events.all.count
        displays.icon = ZoneDisplays.a
        hiddenExtension.visibleValue = true
        rig.bar.layout()
        #expect(await Self.wait(rig) { rig.controller.visibility == Self.hiddenShown && !rig.controller.isChanging })
        let causes = Self.causes(rig.events(after: before))
        #expect(causes.contains(.recovered))
        #expect(!causes.contains(.room))
    }

    @Test(
        "R3.h: as R3.b with the pointer in the LG's menu bar, the recovery waits for it to leave and takes the hold",
        .tags(.negative))
    func waitingRecoveryTakesTheHold() async throws {
        let pointer = FakePointer()
        let (rig, displays) = Self.rig(on: ZoneDisplays.b, pointer: pointer)
        let hiddenExtension = try await Self.problemOnTheWayToTheLG(rig)
        let before = rig.events.all.count
        pointer.inMenuBar = true
        displays.icon = ZoneDisplays.a
        hiddenExtension.visibleValue = true
        rig.bar.layout()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(rig.controller.visibility == .allShown)
        #expect(!Self.causes(rig.events(after: before)).contains(.room))
        pointer.inMenuBar = false
        #expect(await Self.wait(rig) { rig.controller.visibility == Self.hiddenShown && !rig.controller.isChanging })
        let causes = Self.causes(rig.events(after: before))
        #expect(causes.contains(.recovered))
        #expect(!causes.contains(.room))
    }

    @Test("R3.c: with the setting off, the windows going to the LG change nothing", .tags(.negative))
    func settingOffChangesNothing() async {
        let displays = ZoneDisplays.both(icon: ZoneDisplays.b)
        let rig = Rig(zonesAtQuit: .collapsed, displays: displays)
        rig.bar.moveWindows(to: .builtIn)
        await rig.start()
        let before = rig.events.all.count
        Self.move(rig, displays, to: ZoneDisplays.a)
        #expect(await Self.wait(rig) { !rig.controller.isChanging })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.controller.visibility == .collapsed)
        #expect(!Self.causes(rig.events(after: before)).contains(.room))
        #expect(!rig.events(after: before).contains { if case .room = $0 { true } else { false } })
    }

    @Test("R3.d: a copy started to collapse after launch restores every zone collapsed, held or not", .tags(.negative))
    func collapseAfterLaunchSkipsTheHold() async {
        let (rig, _) = Self.rig(collapseAfterLaunch: true)
        await rig.start()
        #expect(rig.controller.visibility == .collapsed)
    }

    @Test("R3.e: held on the LG, turning the setting off takes the zones back to the user's choice for the room")
    func turningTheSettingOff() async {
        let (rig, _) = Self.rig()
        await rig.start()
        #expect(rig.controller.visibility == Self.hiddenShown)
        let before = rig.events.all.count
        rig.controller.showsHiddenWithRoom = false
        #expect(await Self.wait(rig) { rig.controller.visibility == .collapsed && !rig.controller.isChanging })
        #expect(Self.changes(rig.events(after: before)).contains { $0.0 == .collapsed && $0.1 == .room })
        #expect(!rig.store.settings.menuBar.showsHiddenWithRoom)
    }
}
