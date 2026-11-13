import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The saved layout and NookBar's arranging, on a fake bar that NookBar's drags rearrange as macOS would (R1 to R6,
/// R9). No test posts an event or makes a status item.
@Suite("Layout controller")
struct LayoutControllerTests {
    private func key(_ name: String) -> ItemKey {
        FakeArrangeBar.key(name)
    }

    // MARK: R3: saving

    @Test("the first reading the gate records makes Everyday from the bar, left to right in each zone (R3.a)")
    func firstSave() {
        let rig = LayoutRig(saved: nil)
        rig.note(.record)
        #expect(rig.store.saves == 1)
        #expect(rig.store.profiles?.active?.name == "Everyday")
        #expect(rig.saved == LayoutRig.standardLayout)
        #expect(
            rig.events.contains(
                .saved(LayoutCounts(visible: 2, hidden: 1, alwaysHidden: 1, unplaced: 0), created: true)))
    }

    @Test(
        "an unsettled reading, a paused recording or an item known only by its place saves nothing (R3.b)",
        .tags(.negative))
    func nothingSaved() {
        let rig = LayoutRig(saved: nil)
        rig.note(.hold([.unsettled]))
        #expect(rig.store.saves == 0)
        let paused = LayoutRig(settings: NookBarSettings(layoutUnsettled: true))
        paused.bar.slots.swapAt(7, 8)
        paused.note(.hold([.recordingPaused]))
        #expect(paused.store.saves == 0)
        let unnamed = LayoutRig(
            bar: FakeArrangeBar([
                .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider), .own(.hiddenExtension),
                .own(.icon), .item("a"), .item("a"),
            ]), saved: nil)
        unnamed.note(.record)
        #expect(unnamed.store.saves == 0)
        #expect(unnamed.dragger.drags.isEmpty)
    }

    @Test("a reading that changes nothing writes nothing", .tags(.negative))
    func unchangedWritesNothing() {
        let rig = LayoutRig(saved: nil)
        rig.note(.record)
        rig.note(.record)
        #expect(rig.store.saves == 1)
    }

    @Test("a reading taken while a zone was collapsed is no full reading and saves nothing", .tags(.negative))
    func collapsedReading() {
        let rig = LayoutRig(saved: nil)
        let reading = MenuBarReading(
            scan: rig.bar.scan, readAt: rig.time.now(), readDate: Date(), zonesShown: false)
        rig.controller.noteReading(reading, mainMenuBarOnScreen: true, decision: .record)
        #expect(rig.store.saves == 0)
        #expect(rig.controller.lastFullReading == nil)
    }

    // MARK: R1: arranging in Settings

    @Test("moving a visible item to Hidden drags it once, right of the always-hidden pair, and saves (R1.a)")
    func moveToHidden() async throws {
        let rig = LayoutRig()
        rig.note(.record)
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .settings, result: .done(drags: 1)))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.dragger.drags.first?.pace == .quick)
        #expect(rig.bar.slots[3] == .item("a"))
        #expect(rig.saved?.hidden == [key("a"), key("h")])
        #expect(rig.saved?.visible == [key("b")])
        #expect(rig.zones.begins == 1)
        #expect(rig.zones.ends == 1)
    }

    @Test(
        "an Apply whose last reading misses a slow app saves its arrangement, the slow app's item where it was",
        .tags(.negative))
    func applyWithAnIncompleteLastReading() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.append(.item("c"))
        let saved = Arrangement(
            visible: [key("a"), key("b"), key("c")], hidden: [key("h")], alwaysHidden: [key("x")])
        let rig = LayoutRig(bar: bar, saved: saved)
        rig.note(.record)
        rig.scanner.slowApp = (item: "a", afterScans: rig.scanner.scans + 3)
        rig.controller.move(key("h"), to: .visible)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.saved?.visible == [key("h"), key("a"), key("b"), key("c")])
        #expect(rig.saved?.hidden == [])
    }

    @Test(
        "a run whose last reading misses the item it dragged fails with incompleteReading and saves nothing (R12.b)",
        .tags(.negative))
    func draggedItemMissingFromLastReading() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.scanner.slowApp = (item: "h", afterScans: rig.scanner.scans + 3)
        rig.controller.move(key("h"), to: .visible)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.incompleteReading, drags: 1))
        #expect(rig.saved == LayoutRig.standardLayout)
    }

    @Test("an edit that leaves the bar as it is posts nothing (R1.b)")
    func editThatChangesNothing() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.controller.move(key("h"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 0))
        #expect(rig.dragger.drags.isEmpty)
    }

    @Test("without Accessibility an edit posts nothing, saves nothing and names Accessibility (R1.c)", .tags(.negative))
    func noAccessibility() async {
        let rig = LayoutRig(accessibility: false)
        rig.note(.record)
        let saves = rig.store.saves
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle())
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.store.saves == saves)
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .settings, result: .refused(.noAccessibility)))
        let noLeave = LayoutRig()
        noLeave.dragger.canPost = false
        noLeave.note(.record)
        noLeave.controller.move(key("a"), to: .hidden)
        #expect(await noLeave.settle())
        #expect(noLeave.dragger.drags.isEmpty)
        #expect(noLeave.zones.begins == 0)
    }

    @Test(
        "when macOS ignores every drag, a held second pass follows, then notReached, and nothing is saved (R1.d)",
        .tags(.negative))
    func ignoredDrags() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.bar.ignoresDrags = true
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.notReached, drags: 2))
        #expect(rig.dragger.drags.map(\.pace) == [.quick, .held])
        #expect(rig.saved == LayoutRig.standardLayout)
        #expect(!rig.settings.settings.layoutUnsettled)
    }

    @Test("two edits 0.2 s apart make one run, 0.5 s after the second (R9.a)")
    func editsWaitForQuiet() async throws {
        let rig = LayoutRig(realTime: true)
        rig.note(.record)
        let scansBefore = rig.scanner.scans
        rig.controller.move(key("a"), to: .hidden)
        try await Task.sleep(for: .milliseconds(200))
        #expect(rig.controller.activity == .waiting)
        rig.controller.move(key("b"), to: .alwaysHidden)
        let second = ContinuousClock.now
        try await Task.sleep(for: .milliseconds(350))
        #expect(rig.scanner.scans == scansBefore)
        #expect(await rig.settle(seconds: 10) { rig.controller.lastArrangement != nil })
        #expect(ContinuousClock.now - second >= .milliseconds(500))
        #expect(rig.events.filter { if case .finished = $0 { true } else { false } }.count == 1)
        #expect(rig.saved?.hidden.first == key("a"))
        #expect(rig.saved?.alwaysHidden.first == key("b"))
    }

    @Test("the rows show the last full reading by zone, with the waiting edits applied (R9)")
    func rows() async {
        let rig = LayoutRig()
        rig.note(.hold([.unsettled]))
        #expect(rig.controller.rows(in: .visible).map(\.key) == [key("a"), key("b")])
        #expect(rig.controller.rows(in: .visible).first?.appName == "App A")
        #expect(rig.controller.rows(in: .hidden).map(\.key) == [key("h")])
        #expect(rig.controller.rows(in: .alwaysHidden).map(\.key) == [key("x")])
        rig.controller.move(key("b"), to: .hidden)
        #expect(rig.controller.rows(in: .hidden).map(\.key) == [key("b"), key("h")])
        #expect(rig.controller.rows(in: .visible).map(\.key) == [key("a")])
    }

    // MARK: R2: new items

    @Test("a new item at the far left goes first in Hidden with one drag, and the layout records it (R2.a)")
    func newItemIntoHidden() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("new"), at: 0)
        let rig = LayoutRig(bar: bar)
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .placement, result: .done(drags: 1)))
        #expect(rig.bar.slots[3] == .item("new"))
        #expect(rig.saved?.hidden == [key("new"), key("h")])
        #expect(rig.store.profiles?.active?.unplaced == [])
    }

    @Test("with Visible for new items, the new item goes right of the icon (R2.b)")
    func newItemIntoVisible() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("new"), at: 0)
        var settings = NookBarSettings.defaults
        settings.menuBar.newItemZone = .visible
        let rig = LayoutRig(bar: bar, settings: settings)
        rig.note(.record)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.bar.slots[7] == .item("new"))
        #expect(rig.saved?.visible == [key("new"), key("a"), key("b")])
    }

    @Test(
        "without leave to drag a new item is recorded where it sits and unplaced, then placed once dragging works (R2.c)"
    )
    func unplacedThenPlaced() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("new"), at: 0)
        let rig = LayoutRig(bar: bar)
        rig.dragger.canPost = false
        rig.note(.record)
        #expect(await rig.settle())
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.saved?.alwaysHidden == [key("new"), key("x")])
        #expect(rig.store.profiles?.active?.unplaced == [key("new")])
        #expect(rig.events.contains(.unplaced(1)))
        rig.dragger.canPost = true
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.saved?.hidden == [key("new"), key("h")])
        #expect(rig.store.profiles?.active?.unplaced == [])
    }

    @Test("a new item NookBar failed to place is not tried again this session (R2.d)", .tags(.negative))
    func notTriedTwice() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("new"), at: 0)
        bar.ignoresDrags = true
        let rig = LayoutRig(bar: bar)
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        let drags = rig.dragger.drags.count
        #expect(drags == 2)
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle())
        #expect(rig.dragger.drags.count == drags)
    }

    @Test(
        "a new item NookBar failed to place stays unplaced in what it records next, so a later session tries again (R2.e)"
    )
    func failedPlacementStaysUnplaced() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("new"), at: 0)
        let rig = LayoutRig(bar: bar)
        rig.conditions.current = DragConditions(zoomOn: true)
        rig.note(.record)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.blocked(.zoom)))
        bar.slots.insert(.item("other"), at: 0)
        rig.note(.record)
        #expect(await rig.settle())
        #expect(rig.store.profiles?.active?.unplaced == [key("new")])
        rig.note(.record)
        #expect(await rig.settle())
        #expect(rig.saved?.alwaysHidden.contains(key("new")) == true)
        #expect(rig.store.profiles?.active?.unplaced == [key("new"), key("other")])
    }

    @Test(
        "a new item the user puts in a zone in Settings after NookBar failed to place it is no longer unplaced (R2.f)")
    func userPlacesUnplacedItem() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("new"), at: 0)
        let rig = LayoutRig(bar: bar)
        rig.conditions.current = DragConditions(zoomOn: true)
        rig.note(.record)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        rig.note(.record)
        #expect(await rig.settle())
        #expect(rig.store.profiles?.active?.unplaced == [key("new")])
        rig.conditions.current = DragConditions()
        rig.controller.move(key("new"), to: .visible)
        #expect(await rig.settle { rig.controller.lastArrangement?.kind == .settings })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.saved?.visible == [key("new"), key("a"), key("b")])
        #expect(rig.store.profiles?.active?.unplaced == [])
    }

    @Test("Keep This Layout keeps every item where it is, so none of them stays unplaced (R4, R2.f)")
    func keepPlacesUnplacedItems() async {
        let rig = LayoutRig(settings: NookBarSettings(layoutUnsettled: true), unplaced: [key("x")])
        #expect(rig.store.profiles?.active?.unplaced == [key("x")])
        rig.controller.keepThisLayout()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 0))
        #expect(rig.store.profiles?.active?.unplaced == [])
    }

    @Test("a run waiting to start already holds every zone shown, so the launch's restore waits for it (D9, Q10)")
    func queuedRunHoldsTheZones() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("new"), at: 0)
        let rig = LayoutRig(bar: bar)
        rig.note(.hold([.unsettled]))
        #expect(rig.zones.begins == 1)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.zones.begins == rig.zones.ends)
    }

    @Test("with nothing saved yet, no item is new", .tags(.negative))
    func nothingNewWithoutLayout() async {
        let rig = LayoutRig(saved: nil)
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle())
        #expect(rig.dragger.drags.isEmpty)
    }

    // MARK: R4: the unsettled layout

    @Test("a run that moved one item and then failed marks the layout unsettled and writes it at once (R4.a)")
    func failedRunMarksUnsettled() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.bar.acceptedDrags = 1
        rig.controller.move(key("a"), to: .alwaysHidden)
        rig.controller.move(key("b"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        guard case .failed(.notReached, let drags) = rig.controller.lastArrangement?.result else {
            Issue.record("expected notReached, got \(String(describing: rig.controller.lastArrangement))")
            return
        }
        #expect(drags == 3)
        #expect(rig.settings.settings.layoutUnsettled)
        #expect(rig.settings.flushed?.layoutUnsettled == true)
        #expect(rig.saved == LayoutRig.standardLayout)
        #expect(rig.events.contains(.unsettled))
    }

    @Test("after a crash, a launch reading that matches the saved layout clears the flag and recording goes on (R4.b)")
    func matchClearsFlag() async {
        let rig = LayoutRig(settings: NookBarSettings(layoutUnsettled: true))
        rig.note(.hold([.recordingPaused]))
        #expect(!rig.settings.settings.layoutUnsettled)
        #expect(rig.settings.flushes == 1)
        #expect(rig.events.contains(.resumed(.matched)))
        #expect(!rig.controller.isUnsettled)
    }

    @Test(
        "while the bar is away from the saved layout nothing is saved or placed; Restore drags it back (R4.c)",
        .tags(.negative))
    func restore() async {
        let bar = FakeArrangeBar.standard()
        bar.slots = [
            .item("new"), .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"),
            .item("a"), .own(.hiddenDivider), .own(.hiddenExtension), .own(.icon), .item("b"),
        ]
        let rig = LayoutRig(bar: bar, settings: NookBarSettings(layoutUnsettled: true))
        rig.note(.hold([.recordingPaused]))
        #expect(await rig.settle())
        #expect(rig.store.saves == 0)
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.settings.settings.layoutUnsettled)
        rig.controller.restore()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.bar.slots.firstIndex(of: .item("a")) == 8)
        #expect(!rig.settings.settings.layoutUnsettled)
        #expect(rig.events.contains(.resumed(.restored)))
    }

    @Test("Keep This Layout saves the bar as it is, read with every zone shown, and clears the flag")
    func keepThisLayout() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.swapAt(7, 8)
        let rig = LayoutRig(bar: bar, settings: NookBarSettings(layoutUnsettled: true))
        rig.controller.keepThisLayout()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 0))
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.saved?.visible == [key("b"), key("a")])
        #expect(!rig.settings.settings.layoutUnsettled)
        #expect(rig.zones.begins == 1)
    }

    @Test("with nothing saved, the first full reading clears the flag")
    func flagWithoutLayout() {
        let rig = LayoutRig(saved: nil, settings: NookBarSettings(layoutUnsettled: true))
        rig.note(.hold([.recordingPaused, .unsettled]))
        #expect(!rig.settings.settings.layoutUnsettled)
        #expect(rig.events.contains(.resumed(.noLayout)))
        #expect(rig.store.saves == 0)
    }

    @Test("a reading that comes while NookBar arranges records nothing (R4.d)", .tags(.negative))
    func nothingWhileArranging() async {
        let rig = LayoutRig()
        rig.note(.record)
        let saves = rig.store.saves
        rig.dragger.holds = true
        rig.controller.move(key("a"), to: .hidden)
        let end = Date().addingTimeInterval(3)
        while !rig.dragger.waiting, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(rig.controller.isArranging)
        rig.bar.slots.swapAt(7, 8)
        rig.note(.record)
        #expect(rig.store.saves == saves)
        rig.dragger.holds = false
        rig.dragger.resume()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
    }

    // MARK: R5, R6: refusals and interruptions

    @Test("with Zoom on the run is refused before every zone shows, and nothing is posted (R5.a)", .tags(.negative))
    func zoomRefuses() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.conditions.current = DragConditions(zoomOn: true)
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.blocked(.zoom)))
        #expect(rig.zones.begins == 0)
        #expect(rig.dragger.drags.isEmpty)
    }

    @Test("a mouse that moved 0.1 s ago is waited for, and the drag follows once it is still (R5.c)")
    func waitsForTheMouse() async {
        let rig = LayoutRig()
        rig.note(.record)
        // The checks before the queued run and before it shows the zones, then the one before the drag.
        rig.conditions.queue = [
            DragConditions(), DragConditions(), DragConditions(sinceMouseMoved: .milliseconds(100)),
        ]
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.conditions.reads >= 4)
    }

    /// The 100 ms steps a run waited for a menu or the mouse, read from the fake clock.
    private func safetyWaits(_ rig: LayoutRig) -> Int {
        rig.time.sleeps.filter { $0 == LayoutController.safetyGap }.count
    }

    @Test(
        "a mouse in use at the dragger's own check before the press is waited for 0.3 s, and the drag is tried again (R1.a of SPEC-FURL-2026-11-13-003)"
    )
    func waitsForTheMouseAtThePress() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.dragger.errors = [.mouseInUse]
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.dragger.drags.count == 2)
        #expect(rig.bar.slots[3] == .item("a"))
        #expect(safetyWaits(rig) >= 3)
    }

    @Test(
        "a mouse in use at every one of the dragger's checks refuses the drag after 2 s of waiting in all, the bar and the layout unchanged (R1.b of SPEC-FURL-2026-11-13-003)",
        .tags(.negative))
    func refusesWhileTheMouseStaysInUse() async {
        let rig = LayoutRig()
        rig.note(.record)
        let before = rig.bar.slots
        rig.dragger.everyError = .mouseInUse
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.blocked(.mouseInUse)))
        #expect(rig.dragger.drags.count > 1)
        #expect(safetyWaits(rig) == 20)
        #expect(rig.bar.slots == before)
        #expect(rig.saved == LayoutRig.standardLayout)
    }

    @Test(
        "the waits before a drag and after the dragger's check share one 2 s, not 2 s each (R1.c of SPEC-FURL-2026-11-13-003)",
        .tags(.negative))
    func oneWaitPerDrag() async {
        let rig = LayoutRig()
        rig.note(.record)
        // The checks before the queued run and before it shows the zones, then 1.5 s of a mouse that keeps moving.
        rig.conditions.queue =
            [DragConditions(), DragConditions()]
            + Array(repeating: DragConditions(sinceMouseMoved: .milliseconds(100)), count: 15)
        rig.dragger.everyError = .mouseInUse
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.blocked(.mouseInUse)))
        #expect(rig.dragger.drags.count == 2)
        #expect(safetyWaits(rig) == 20)
    }

    @Test(
        "Stop while a run waits after the dragger's check ends it cancelled, with no further try (R1.d of SPEC-FURL-2026-11-13-003)",
        .tags(.negative))
    func stopWhileWaitingForTheMouse() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.dragger.everyError = .mouseInUse
        rig.dragger.holdsDrag = 1
        rig.controller.move(key("a"), to: .hidden)
        let end = Date().addingTimeInterval(3)
        while !rig.dragger.waiting, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(rig.dragger.drags.count == 1)
        rig.controller.cancel()
        rig.dragger.resume()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.cancelled))
        #expect(rig.dragger.drags.count == 1)
    }

    @Test(
        "a block that comes while a run waits after the dragger's check is read before the next try, which never comes (R1 and INV1 of SPEC-FURL-2026-11-13-003, review F2)",
        .tags(.negative))
    func blockDuringTheWaitAfterTheCheck() async {
        let rig = LayoutRig()
        rig.note(.record)
        let before = rig.bar.slots
        // The checks before the queued run and before it shows the zones, the one before the first try, then Zoom on
        // by the time the 0.3 s after that try's refusal are over.
        rig.conditions.queue = [DragConditions(), DragConditions(), DragConditions(), DragConditions(zoomOn: true)]
        rig.dragger.errors = [.mouseInUse]
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.blocked(.zoom)))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.bar.slots == before)
        #expect(rig.saved == LayoutRig.standardLayout)
    }

    @Test(
        "with Mission Control open, as WindowManager draws it on macOS 27.2, the run is refused before every zone shows (R2.d of SPEC-FURL-2026-11-13-003)",
        .tags(.negative))
    func missionControlRefuses() async {
        let rig = LayoutRig()
        rig.note(.record)
        let display = ScreenRect(x: 0, y: 0, width: 2560, height: 1440)
        rig.conditions.current = DragConditions(
            windows: [OwnedWindow(bundleIdentifier: "com.apple.WindowManager", layer: 19, bounds: display)],
            displays: [display])
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.blocked(.missionControl)))
        #expect(rig.zones.begins == 0)
        #expect(rig.dragger.drags.isEmpty)
    }

    @Test(
        "a drag a Space change interrupts ends the run as interrupted; a Space change and quitting release the drag (R6)"
    )
    func interrupted() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.dragger.nextError = .interrupted
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.interrupted, drags: 1))
        rig.controller.spaceChanged()
        #expect(rig.dragger.releases == 1)
        rig.controller.stop()
        #expect(rig.dragger.releases == 2)
    }

    @Test("quitting in the middle of a run posts no further drag (HIDE-34)", .tags(.negative))
    func stopEndsTheRun() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.dragger.holds = true
        rig.controller.move(key("a"), to: .alwaysHidden)
        rig.controller.move(key("b"), to: .hidden)
        let end = Date().addingTimeInterval(3)
        while !rig.dragger.waiting, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(rig.dragger.drags.count == 1)
        rig.controller.stop()
        #expect(rig.dragger.releases == 1)
        rig.dragger.holds = false
        rig.dragger.resume()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.controller.lastArrangement?.result == .failed(.interrupted, drags: 1))
    }

    @Test(
        "quitting after a run's first drag writes the unsettled flag at once, before the run comes back (HIDE-22, R4)")
    func stopAfterADragMarksUnsettled() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.dragger.holdsDrag = 2
        rig.controller.move(key("a"), to: .alwaysHidden)
        rig.controller.move(key("b"), to: .hidden)
        let end = Date().addingTimeInterval(3)
        while !rig.dragger.waiting, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(rig.dragger.drags.count == 2)
        #expect(!rig.controller.isUnsettled)
        rig.controller.stop()
        #expect(rig.controller.isUnsettled)
        #expect(rig.settings.flushed?.layoutUnsettled == true)
        rig.dragger.resume()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
    }

    @Test("quitting during a run's first drag, which is released at its start, leaves the flag off", .tags(.negative))
    func stopDuringTheFirstDragLeavesTheFlag() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.dragger.holdsDrag = 1
        rig.controller.move(key("a"), to: .alwaysHidden)
        let end = Date().addingTimeInterval(3)
        while !rig.dragger.waiting, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        rig.controller.stop()
        #expect(!rig.controller.isUnsettled)
        #expect(rig.settings.flushes == 0)
        rig.dragger.nextError = .interrupted
        rig.dragger.resume()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
    }

    @Test("after stop, no reading or edit starts a run (HIDE-34)", .tags(.negative))
    func nothingRunsAfterStop() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("new"), at: 0)
        let rig = LayoutRig(bar: bar)
        rig.controller.stop()
        rig.note(.hold([.unsettled]))
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle())
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.controller.lastArrangement == nil)
    }

    @Test("a drag whose points are off every menu bar is not posted: notFound", .tags(.negative))
    func pointsOffTheBar() async {
        let rig = LayoutRig(displays: [])
        rig.note(.record)
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.notFound))
        #expect(rig.dragger.drags.isEmpty)
    }

    // MARK: Logs and Copy Diagnostics

    @Test("the first reading with every zone shown logs NookBar's Accessibility frames, once (Q15)")
    func framesLoggedOnce() {
        let rig = LayoutRig()
        rig.note(.record)
        rig.note(.record)
        let frames = rig.events.filter { if case .accessibilityFrames = $0 { true } else { false } }
        #expect(frames.count == 1)
        #expect(
            frames.first?.logLine.hasPrefix(
                "Accessibility frames of NookBar's items: always-hidden-divider at 1724, 1 pt; always-hidden-extension at 1741, 0 pt"
            )
                == true)
    }

    @Test("Copy Diagnostics gets the saved layout's counts, the last run and the drags")
    func diagnostics() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(
            rig.controller.diagnostics
                == LayoutDiagnostics(
                    saved: LayoutCounts(visible: 1, hidden: 2, alwaysHidden: 1, unplaced: 0),
                    lastArrangement: "settings, done after 1 drag", dragsThisSession: 1))
    }
}
