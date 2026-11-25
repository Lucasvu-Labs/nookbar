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
        #expect(rig.dragger.drags.first?.pace == .snappy)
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
        "when macOS ignores a snappy pass 1 drag, a held second pass follows, then notReached, and nothing is saved (R1.d, SPEC-005 R2.a)",
        .tags(.negative))
    func ignoredDrags() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.bar.ignoresDrags = true
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.notReached, drags: 2))
        #expect(rig.dragger.drags.map(\.pace) == [.snappy, .held])
        #expect(rig.saved == LayoutRig.standardLayout)
        #expect(!rig.settings.settings.layoutUnsettled)
    }

    @Test("two edits 0.5 s apart make one run, at least 0.9 s after the second (SPEC-002 R2.a)")
    func editsWaitForQuiet() async throws {
        let rig = LayoutRig(realTime: true)
        rig.note(.record)
        let scansBefore = rig.scanner.scans
        rig.controller.move(key("a"), to: .hidden)
        try await Task.sleep(for: .milliseconds(500))
        #expect(rig.controller.activity == .waiting)
        rig.controller.move(key("b"), to: .alwaysHidden)
        let second = ContinuousClock.now
        try await Task.sleep(for: .milliseconds(700))
        #expect(rig.scanner.scans == scansBefore)
        #expect(await rig.settle(seconds: 10) { rig.controller.lastArrangement != nil })
        #expect(ContinuousClock.now - second >= .milliseconds(900))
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

    // MARK: SPEC-FURL-2026-11-18-006: readings under Mission Control, and Spotlight as Siri AI draws it

    @Test(
        "a reading taken while Mission Control is open is not used: the run waits for it to close, reads again and ends done (R1.a of SPEC-FURL-2026-11-18-006)"
    )
    func waitsForMissionControlAfterTheDrag() async {
        let rig = LayoutRig()
        rig.note(.record)
        let missionControl = rig.missionControl
        rig.dragger.afterDrop = { await missionControl.open(for: .seconds(3)) }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.saved?.hidden == [key("a"), key("h")])
        #expect(!rig.controller.isUnsettled)
        #expect(rig.events.contains { if case .waitedForMissionControl = $0 { true } else { false } })
    }

    @Test(
        "a run whose first reading would fall under Mission Control plans from one taken after it closed, not refused controls-missing (R1.b of SPEC-FURL-2026-11-18-006)"
    )
    func waitsForMissionControlBeforeTheFirstReading() async {
        let rig = LayoutRig()
        rig.note(.record)
        let missionControl = rig.missionControl
        rig.zones.onBeginArranging = { missionControl.open(for: .seconds(2)) }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.saved?.hidden == [key("a"), key("h")])
    }

    @Test(
        "a repair of NookBar's controls whose readings would fall under Mission Control waits and repairs, not refused controls-missing (R1.c of SPEC-FURL-2026-11-18-006)"
    )
    func repairWaitsForMissionControl() async {
        let broken = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .own(.icon), .item("a"),
        ])
        broken.allowsControlDrags = true
        let rig = LayoutRig(bar: broken)
        rig.zones.reflectsBarOrder = true
        let missionControl = rig.missionControl
        rig.zones.onBeginArranging = { missionControl.open(for: .seconds(2)) }
        #expect(await rig.controller.repairControlsAndWait())
        #expect(rig.controller.lastArrangement?.kind == .repair)
        #expect(rig.zones.canArrange)
    }

    @Test(
        "Mission Control left open after a drag ends the run blocked after 10 s of waiting, with no further drag, nothing saved and the layout unsettled (R1.d of SPEC-FURL-2026-11-18-006)",
        .tags(.negative))
    func missionControlOutlastsTheWaitAfterADrag() async {
        let rig = LayoutRig()
        rig.note(.record)
        let saves = rig.store.saves
        let missionControl = rig.missionControl
        rig.dragger.afterDrop = { await missionControl.open(for: .seconds(60)) }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.blocked(.missionControl), drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.store.saves == saves)
        #expect(rig.saved == LayoutRig.standardLayout)
        #expect(rig.controller.isUnsettled)
        #expect(safetyWaits(rig) == 100)
    }

    @Test(
        "Mission Control left open from the moment every zone shows refuses the run after 10 s of waiting, with no drag and the layout settled (R1.e of SPEC-FURL-2026-11-18-006)",
        .tags(.negative))
    func missionControlOutlastsTheWaitBeforeAnyDrag() async {
        let rig = LayoutRig()
        rig.note(.record)
        let missionControl = rig.missionControl
        rig.zones.onBeginArranging = { missionControl.open(for: .seconds(60)) }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.blocked(.missionControl)))
        #expect(rig.dragger.drags.isEmpty)
        #expect(!rig.controller.isUnsettled)
        #expect(safetyWaits(rig) == 100)
    }

    @Test(
        "Stop while a run waits for Mission Control after its drag ends it cancelled, with no further drag and the layout unsettled (R1.f of SPEC-FURL-2026-11-18-006)",
        .tags(.negative))
    func stopWhileWaitingForMissionControl() async {
        let rig = LayoutRig()
        rig.note(.record)
        let missionControl = rig.missionControl
        rig.dragger.afterDrop = { await missionControl.open(for: .seconds(60)) }
        let controller = rig.controller
        // Stop at the first look that finds Mission Control open, which is while the run waits after its drag.
        missionControl.onLook = { open in
            if open {
                controller.cancel()
            }
        }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.cancelled, drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.saved == LayoutRig.standardLayout)
        #expect(rig.controller.isUnsettled)
    }

    @Test(
        "Clean Setup that Mission Control stops after its first drag ends with no mode on and the layout unsettled (R1.g of SPEC-FURL-2026-11-18-006)",
        .tags(.negative))
    func cleanSetupLeftHalfwayByMissionControl() async {
        let rig = LayoutRig()
        rig.note(.record)
        let missionControl = rig.missionControl
        rig.dragger.afterDrop = { await missionControl.open(for: .seconds(60)) }
        #expect(rig.controller.startCleanSetup() == nil)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.blocked(.missionControl), drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.controller.mode == nil)
        #expect(rig.controller.isUnsettled)
    }

    @Test(
        "Mission Control left open after a drag that only repaired NookBar's controls ends the run blocked with the layout settled (R1.h of SPEC-FURL-2026-11-18-006)",
        .tags(.negative))
    func repairDragsAloneLeaveTheLayoutSettled() async {
        let broken = FakeArrangeBar([
            .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .item("pen"),
            .own(.icon), .item("a"),
        ])
        broken.allowsControlDrags = true
        let rig = LayoutRig(bar: broken)
        rig.zones.reflectsBarOrder = true
        let missionControl = rig.missionControl
        rig.dragger.afterDrop = { await missionControl.open(for: .seconds(60)) }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement?.kind == .settings })
        #expect(rig.controller.lastArrangement?.result == .failed(.blocked(.missionControl), drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(!rig.controller.isUnsettled)
    }

    @Test(
        "with Spotlight open, as Siri AI draws it on macOS 27.2, a profile switch is refused before every zone shows (R2.d of SPEC-FURL-2026-11-18-006)",
        .tags(.negative))
    func siriSpotlightRefusesASwitch() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        rig.note(.record)
        let field = OwnedWindow(
            bundleIdentifier: "com.apple.campo", layer: 23, bounds: ScreenRect(x: 960, y: 432, width: 640, height: 57))
        rig.conditions.current = DragConditions(
            windows: [field], displays: [ScreenRect(x: 0, y: 0, width: 2560, height: 1440)])
        #expect(rig.controller.requestProfile(ProfileSample.workID, source: .automation) == .accepted)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .refused(.blocked(.spotlight)))
        #expect(rig.zones.begins == 0)
        #expect(rig.dragger.drags.isEmpty)
    }

    // MARK: SPEC-FURL-2026-11-21-006: readings while the main display's menu bar is hidden

    private func waitedForMenuBar(_ rig: LayoutRig) -> Bool {
        rig.events.contains { if case .waitedForMenuBar = $0 { true } else { false } }
    }

    @Test(
        "a reading taken while the main menu bar is hidden is not used: the run waits for the bar to show, reads again and ends done (R1.a of SPEC-FURL-2026-11-21-006)"
    )
    func waitsForTheMenuBarAfterTheDrag() async {
        let rig = LayoutRig()
        rig.note(.record)
        let menuBar = rig.mainMenuBar
        rig.dragger.afterDrop = { await menuBar.hide(for: .seconds(3)) }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.saved?.hidden == [key("a"), key("h")])
        #expect(!rig.controller.isUnsettled)
        #expect(waitedForMenuBar(rig))
    }

    @Test(
        "a main menu bar left hidden after a drag ends the run blocked after 10 s of waiting, with nothing saved, the layout unsettled and the log saying the bar could not be read (R1.b of SPEC-FURL-2026-11-21-006)",
        .tags(.negative))
    func hiddenMenuBarOutlastsTheWaitAfterADrag() async {
        let rig = LayoutRig()
        rig.note(.record)
        let saves = rig.store.saves
        let menuBar = rig.mainMenuBar
        rig.dragger.afterDrop = { await menuBar.hide(for: .seconds(60)) }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.blocked(.menuBarHidden), drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.store.saves == saves)
        #expect(rig.saved == LayoutRig.standardLayout)
        #expect(rig.controller.isUnsettled)
        #expect(safetyWaits(rig) == 100)
        #expect(rig.events.contains(.unsettledUnread))
        #expect(!rig.events.contains(.unsettled))
    }

    @Test(
        "Mission Control and then a hidden main menu bar after a drag share one 10 s wait, and the run ends blocked by the bar (R1.c of SPEC-FURL-2026-11-21-006)",
        .tags(.negative))
    func missionControlAndAHiddenMenuBarShareTheWait() async {
        let rig = LayoutRig()
        rig.note(.record)
        let missionControl = rig.missionControl
        let menuBar = rig.mainMenuBar
        rig.dragger.afterDrop = {
            await missionControl.open(for: .seconds(6))
            await menuBar.hide(after: .seconds(6), for: .seconds(6))
        }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.blocked(.menuBarHidden), drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(safetyWaits(rig) == 100)
    }

    @Test(
        "Stop while a run waits for the main menu bar after its drag ends it cancelled at once, with the layout unsettled (R1.d of SPEC-FURL-2026-11-21-006)",
        .tags(.negative))
    func stopWhileWaitingForTheMenuBar() async {
        let rig = LayoutRig()
        rig.note(.record)
        let menuBar = rig.mainMenuBar
        rig.dragger.afterDrop = { await menuBar.hide(for: .seconds(60)) }
        let controller = rig.controller
        // Stop at the first look that finds the bar hidden, which is while the run waits after its drag.
        menuBar.onLook = { hidden in
            if hidden {
                controller.cancel()
            }
        }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.cancelled, drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.controller.isUnsettled)
        #expect(safetyWaits(rig) < 100)
    }

    @Test(
        "a wait for Mission Control and then a hidden main menu bar logs each with its own time (R1 of SPEC-FURL-2026-11-21-006, review F2)"
    )
    func eachWaitLogsItsOwnTime() async {
        let rig = LayoutRig()
        rig.note(.record)
        let missionControl = rig.missionControl
        let menuBar = rig.mainMenuBar
        rig.dragger.afterDrop = {
            await missionControl.open(for: .seconds(3))
            await menuBar.hide(after: .seconds(3), for: .seconds(2))
        }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        let missionControlWaits = rig.events.compactMap { event -> Int? in
            if case .waitedForMissionControl(let milliseconds) = event { milliseconds } else { nil }
        }
        let menuBarWaits = rig.events.compactMap { event -> Int? in
            if case .waitedForMenuBar(let milliseconds) = event { milliseconds } else { nil }
        }
        #expect(missionControlWaits == [2900])
        #expect(menuBarWaits == [2000])
    }

    @Test(
        "quitting while a run waits for the main menu bar after its drag writes the flag once, saying the bar could not be read (R1 of SPEC-FURL-2026-11-21-006, review F4)",
        .tags(.negative))
    func quitWhileWaitingForTheMenuBar() async {
        let rig = LayoutRig()
        rig.note(.record)
        let menuBar = rig.mainMenuBar
        rig.dragger.afterDrop = { await menuBar.hide(for: .seconds(60)) }
        let controller = rig.controller
        menuBar.onLook = { hidden in
            if hidden {
                controller.stop()
            }
        }
        rig.controller.move(key("a"), to: .hidden)
        let end = Date().addingTimeInterval(3)
        while !rig.controller.isUnsettled || rig.controller.isArranging, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.controller.isUnsettled)
        #expect(rig.events.filter { $0 == .unsettledUnread }.count == 1)
        #expect(!rig.events.contains(.unsettled))
        #expect(rig.dragger.drags.count == 1)
    }

    @Test(
        "Keep This Layout, which drags nothing, does not wait for a hidden main menu bar (R1.e of SPEC-FURL-2026-11-21-006)",
        .tags(.negative))
    func keepDoesNotWaitForTheMenuBar() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.mainMenuBar.hide(for: .seconds(60))
        rig.controller.keepThisLayout()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.kind == .keep)
        #expect(safetyWaits(rig) == 0)
        #expect(!waitedForMenuBar(rig))
    }

    @Test(
        "a main menu bar that hides during every reading counts each dropped reading against the 10 s wait, so the run ends blocked instead of reading on (R1.f of SPEC-FURL-2026-11-21-006)",
        .tags(.negative))
    func aBarHiddenDuringEveryReadingEndsTheWait() async {
        let rig = LayoutRig()
        rig.note(.record)
        let menuBar = rig.mainMenuBar
        rig.dragger.afterDrop = { await menuBar.hideDuringScans() }
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle(seconds: 10) { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.result == .failed(.blocked(.menuBarHidden), drags: 1))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.scanner.scans < 250)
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

    @Test(
        "a new edit during the 450 ms arrangeCloseDelay keeps zones continuously open without closing (SPEC-002 R3.b)",
        .tags(.negative))
    func newEditWithinArrangeCloseDelayReusesHold() async {
        let rig = LayoutRig(realTime: true)
        rig.note(.record)
        rig.controller.move(key("a"), to: .hidden)
        let waitFinish = Date().addingTimeInterval(5)
        while rig.controller.lastArrangement == nil, Date() < waitFinish {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(rig.zones.begins == 1)
        #expect(rig.zones.ends == 0)
        #expect(rig.controller.activity == .waiting)

        // Second edit arrives well inside the 450 ms close delay.
        rig.controller.move(key("b"), to: .alwaysHidden)
        #expect(await rig.settle(seconds: 10) { rig.saved?.alwaysHidden.first == key("b") })
        #expect(rig.zones.begins == 1)
        #expect(rig.zones.ends == 1)
    }

    @Test(
        "cancel during arrangeCloseDelay ends zones immediately and leaves subsequent edits clean (SPEC-002 R3.c)",
        .tags(.negative))
    func cancelDuringArrangeCloseDelayClosesImmediatelyAndAllowsNextRun() async {
        let rig = LayoutRig(realTime: true)
        rig.note(.record)
        rig.controller.move(key("a"), to: .hidden)
        let waitFinish = Date().addingTimeInterval(5)
        while rig.controller.lastArrangement == nil, Date() < waitFinish {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(rig.controller.activity == .waiting)
        #expect(rig.zones.begins == 1)
        #expect(rig.zones.ends == 0)

        rig.controller.cancel()
        #expect(rig.zones.ends == 1)
        #expect(rig.controller.activity == .idle)

        // A follow-up edit runs normally instead of getting stuck on a stale cancelRequested flag.
        rig.controller.move(key("b"), to: .alwaysHidden)
        #expect(await rig.settle(seconds: 10) { rig.saved?.alwaysHidden.first == key("b") })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
    }

    @Test(
        "R4.a: noteReading auto-repairs out-of-order and swapped controls once when canDrag == true even while unsettled"
    )
    func autoRepairsOutOfOrderOnReading() async {
        // Swapped controls (`alwaysHiddenDivider` right of `hiddenDivider`, failing `ArrangementPlanner.read` / `isFull`)
        // plus unsettled flag still trigger auto-repair once.
        let swapped = FakeArrangeBar([
            .item("x"), .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension),
            .item("pen"), .own(.icon), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("a"),
        ])
        swapped.allowsControlDrags = true
        let rig = LayoutRig(bar: swapped, settings: NookBarSettings(layoutUnsettled: true))
        rig.zones.reflectsBarOrder = true
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement?.kind == .repair })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 4))
        #expect(rig.zones.canArrange)
        #expect(!rig.zones.isOutOfOrder)
        #expect(
            rig.bar.slots.filter { if case .own = $0 { true } else { false } } == [
                .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider),
                .own(.hiddenExtension), .own(.icon),
            ])
        #expect(rig.controller.lastFullReading != nil)
    }

    @Test("automatic repairs stop after 3 in 10 minutes, and come back once 10 minutes have passed (R5.a of 11-19-001)")
    func autoRepairsCapped() async throws {
        let swapped: [FakeArrangeBar.Slot] = [
            .item("x"), .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension),
            .item("pen"), .own(.icon), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("a"),
        ]
        let bar = FakeArrangeBar(swapped)
        bar.allowsControlDrags = true
        let rig = LayoutRig(bar: bar)
        rig.zones.reflectsBarOrder = true
        func repairs() -> Int {
            rig.events.filter { if case .finished(.repair, .done) = $0 { true } else { false } }.count
        }
        for round in 1...3 {
            rig.bar.slots = swapped
            rig.note()
            #expect(await rig.settle { repairs() == round })
        }
        rig.bar.slots = swapped
        rig.note()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(await rig.settle())
        #expect(repairs() == 3)
        #expect(rig.zones.isOutOfOrder)
        try await rig.time.sleep(.seconds(600))
        rig.note()
        #expect(await rig.settle { repairs() == 4 })
        #expect(!rig.zones.isOutOfOrder)
    }

    @Test("R4.a: Settings drag and profile switch repair out-of-order dividers before arranging instead of refusing")
    func moveAndProfileSwitchRepairOutOfOrderFirst() async {
        let broken = FakeArrangeBar([
            .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .item("pen"),
            .own(.icon), .item("a"),
        ])
        broken.allowsControlDrags = true
        let rig = LayoutRig(bar: broken)
        rig.zones.reflectsBarOrder = true
        // Trigger manual Settings drag before any auto-repair reading fires: repairs dividers first, then moves `a`.
        rig.controller.move(key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement?.kind == .settings })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .settings, result: .done(drags: 3)))
        #expect(rig.dragger.drags.map(\.pace) == [.snappy, .snappy, .snappy])
        #expect(rig.zones.canArrange)
        #expect(rig.saved?.hidden.contains(key("a")) == true)

        // Break dividers again and trigger profile switch: repairs before switching instead of switchBlock refusing.
        let secondBroken = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider),
            .item("a"), .own(.hiddenExtension), .own(.icon), .item("h"),
        ])
        secondBroken.allowsControlDrags = true
        let switchRig = LayoutRig(
            bar: secondBroken,
            profiles: ProfileSample.set(
                work: Arrangement(visible: [key("a")], hidden: [key("h")]), everydayLocked: false))
        switchRig.zones.reflectsBarOrder = true
        #expect(switchRig.controller.requestProfile(ProfileSample.workID, source: .settings) == .accepted)
        #expect(await switchRig.settle { switchRig.controller.lastArrangement?.kind == .profile })
        #expect(switchRig.controller.lastArrangement == LastArrangement(kind: .profile, result: .done(drags: 3)))
        #expect(switchRig.zones.canArrange)
    }

    @Test(
        "R4.b: recordsDrags skips auto-repair and failed manual repair neither loops nor marks layout unsettled",
        .tags(.negative))
    func recordsDragsSkipsAutoRepairAndFailedRepairDoesNotUnsettle() async {
        let brokenRec = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .own(.icon), .item("a"),
        ])
        brokenRec.allowsControlDrags = true
        let recRig = LayoutRig(bar: brokenRec, recordsDrags: true)
        recRig.dragger.canPost = false
        recRig.zones.reflectsBarOrder = true
        recRig.note(.record)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(recRig.dragger.drags.isEmpty)
        #expect(recRig.controller.lastArrangement == nil)

        // Ignored repair drags fail cleanly with .failed(.controlsOutOfOrder), leave isUnsettled == false, and do not auto-retry endlessly.
        let ignoredBar = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .own(.icon), .item("a"),
        ])
        ignoredBar.ignoresDrags = true
        let failRig = LayoutRig(bar: ignoredBar)
        failRig.zones.reflectsBarOrder = true
        failRig.note(.record)
        #expect(await failRig.settle { failRig.controller.lastArrangement?.kind == .repair })
        #expect(
            failRig.controller.lastArrangement
                == LastArrangement(kind: .repair, result: .failed(.controlsOutOfOrder, drags: 8)))
        #expect(failRig.dragger.drags.count == 8)
        #expect(failRig.dragger.drags.first?.pace == .snappy)
        #expect(failRig.dragger.drags.dropFirst().allSatisfy { $0.pace == .held })
        #expect(!failRig.controller.isUnsettled)
        let dragsAfterFirstAttempt = failRig.dragger.drags.count
        failRig.note(.record)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(failRig.dragger.drags.count == dragsAfterFirstAttempt)
    }

    @Test("manual repairControls refuses with incompleteReading or controlsMissing instead of zonesProblem")
    func repairControlsRefusesIncompleteOrMissing() async {
        let incompleteBar = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .own(.icon), .item("a"),
        ])
        let incompleteRig = LayoutRig(bar: incompleteBar)
        incompleteRig.zones.reflectsBarOrder = true
        incompleteRig.scanner.slowApp = (item: "a", afterScans: 0)
        incompleteRig.controller.repairControls()
        #expect(await incompleteRig.settle { incompleteRig.controller.lastArrangement != nil })
        #expect(
            incompleteRig.controller.lastArrangement
                == LastArrangement(kind: .repair, result: .refused(.incompleteReading)))

        let missingBar = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenExtension), .own(.icon), .item("a"),
        ])
        let missingRig = LayoutRig(bar: missingBar)
        missingRig.zones.reflectsBarOrder = false
        missingRig.zones.isOutOfOrder = true
        missingRig.controller.repairControls()
        #expect(await missingRig.settle { missingRig.controller.lastArrangement != nil })
        #expect(
            missingRig.controller.lastArrangement
                == LastArrangement(kind: .repair, result: .refused(.controlsMissing)))
    }

    @Test("R5: repairControlsAndWait runs serialized repair and returns true on success and false on failure or stop")
    func repairControlsAndWaitOutcomes() async {
        let brokenBar = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .own(.icon), .item("a"),
        ])
        brokenBar.allowsControlDrags = true
        let rig = LayoutRig(bar: brokenBar)
        rig.zones.reflectsBarOrder = true
        rig.zones.isOutOfOrder = true
        let ok = await rig.controller.repairControlsAndWait()
        #expect(ok)
        #expect(rig.zones.canArrange)

        let ignoredBar = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .own(.icon), .item("a"),
        ])
        ignoredBar.ignoresDrags = true
        let failRig = LayoutRig(bar: ignoredBar)
        failRig.zones.reflectsBarOrder = true
        failRig.zones.isOutOfOrder = true
        let failed = await failRig.controller.repairControlsAndWait()
        #expect(!failed)
    }

    @Test(
        "pass 1 caps landing wait at 900 ms before escalating to held pass 2, while pass 2 keeps 2500 ms and marks unsettled on failed restore (SPEC-007 R3.a, R3.b)",
        .tags(.negative))
    func firstPassLandingWaitBoundedAt900ms() async {
        // Saved arrangement expects `a` in Hidden, while current bar has `a` in Visible (`!matches(reading, saved)`).
        let saved = Arrangement(visible: [key("b")], hidden: [key("a"), key("h")], alwaysHidden: [key("x")])
        let rig = LayoutRig(saved: saved)
        rig.bar.ignoresDrags = true
        rig.controller.restore()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(
            rig.controller.lastArrangement == LastArrangement(kind: .restore, result: .failed(.notReached, drags: 2)))
        #expect(rig.dragger.drags.map(\.pace) == [.snappy, .held])
        #expect(rig.settings.settings.layoutUnsettled)
        // Pass 1 waits 900 ms (6 × 150 ms) and Pass 2 waits >= 2500 ms (17 × 150 ms) = 23 landing sleeps total.
        let landingSleeps = rig.time.sleeps.count { $0 == LayoutController.landingGap }
        #expect(landingSleeps == 23)
    }

    @Test(
        "R1.b/R1.c: switching profiles moves own items between zones, Focus Mode preserves own items in Visible, and removeOwnItemKey prunes every profile"
    )
    func ownItemProfileSwitchFocusModeAndRemoval() async {
        let groupID = UUID(uuidString: "00000000-0000-0000-0000-000000000077")!
        let groupKey = ItemKey.ownItem(.group, id: groupID)
        let bar = FakeArrangeBar([
            .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"), .own(.hiddenDivider),
            .own(.hiddenExtension), .own(.icon), .userOwn(.group, groupID), .item("a"), .item("b"),
        ])
        let everyday = Profile(
            id: LayoutRig.everydayID, name: "Everyday", symbol: "menubar.rectangle",
            arrangement: Arrangement(
                visible: [groupKey, key("a"), key("b")], hidden: [key("h")], alwaysHidden: [key("x")]))
        let workID = UUID(uuidString: "00000000-0000-0000-0000-000000000078")!
        let work = Profile(
            id: workID, name: "Work", symbol: "briefcase",
            arrangement: Arrangement(
                visible: [key("a")], hidden: [groupKey, key("b"), key("h")], alwaysHidden: [key("x")]))
        let rig = LayoutRig(
            bar: bar, saved: nil, profiles: ProfileSet(profiles: [everyday, work], activeProfile: LayoutRig.everydayID))
        rig.controller.ownItemSpans = { bar.userOwnSpans }
        rig.note(.record)

        // Switching from Everyday (group in Visible) to Work (group in Hidden) drags groupKey into Hidden.
        #expect(rig.controller.requestProfile(workID, source: .settings) == .accepted)
        #expect(await rig.settle { rig.controller.profiles?.activeProfile == workID })
        #expect(rig.controller.profiles?.active?.arrangement.zone(of: groupKey) == .hidden)

        // Switch back to Everyday (group in Visible), then enable Focus Mode -> groupKey stays in Visible!
        #expect(rig.controller.requestProfile(LayoutRig.everydayID, source: .settings) == .accepted)
        #expect(await rig.settle { rig.controller.profiles?.activeProfile == LayoutRig.everydayID })
        #expect(rig.controller.profiles?.active?.arrangement.zone(of: groupKey) == .visible)

        #expect(rig.controller.setFocusMode(true) == nil)
        #expect(await rig.settle { rig.controller.mode == ProfileMode.focusMode })
        let afterFocus = rig.controller.lastFullReading
        let shownAfterFocus = afterFocus.flatMap {
            try? ArrangementPlanner.read($0.identities, zonesShown: $0.zonesShown).get()
        }
        #expect(shownAfterFocus?.zone(of: groupKey) == .visible)

        #expect(rig.controller.setFocusMode(false) == nil)
        #expect(await rig.settle { rig.controller.mode == nil })

        // Deleting the group prunes its key from every profile in ProfileSet.
        rig.controller.removeOwnItemKey(groupKey)
        #expect(rig.controller.profiles?.profiles.allSatisfy { !$0.arrangement.contains(groupKey) } == true)
    }

    @Test(
        "SPEC-25-001 R3.a, R3.b, R3.c: Settings drags into populated Hidden never untrim controls, empty-Hidden drags untrim only boundary controls with refreshed readings, and ControlRepair untrims then retrims",
        .tags(.negative))
    func selectiveControlUntrimmingDuringArranging() async {
        // R3.a: Populated Hidden (`h` already in Hidden) on right-anchored 1 pt-trimmed bar -> zero untrimming!
        let populatedBar = FakeArrangeBar([
            .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"),
            .own(.hiddenDivider), .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon), .item("a"), .item("b"),
        ])
        populatedBar.trimsControls = true
        let populatedRig = LayoutRig(bar: populatedBar)
        populatedRig.note(.record)
        populatedRig.controller.move(key("a"), to: .hidden)
        #expect(await populatedRig.settle { populatedRig.controller.lastArrangement != nil })
        #expect(populatedRig.controller.lastArrangement == LastArrangement(kind: .settings, result: .done(drags: 1)))
        #expect(populatedRig.saved?.hidden == [key("a"), key("h")])
        #expect(populatedRig.zones.untrimmedHistory.isEmpty)
        #expect(populatedBar.untrimmedControls.isEmpty)

        // R3.b: Empty Hidden on right-anchored 1 pt-trimmed bar, moving `x` (from Always hidden, left of seam!) AND `a`
        // (from Visible, right of seam!) into Hidden in one batch -> step 1 untrims seam + refreshes reading (catching
        // 47 pt leftward shift of `x`), retrims + refreshes reading before step 2, and step 2 runs at 1 pt trimmed!
        let emptyHiddenBar = FakeArrangeBar([
            .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenDivider), .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon), .item("a"), .item("b"),
        ])
        emptyHiddenBar.trimsControls = true
        let emptySaved = Arrangement(visible: [key("a"), key("b")], hidden: [], alwaysHidden: [key("x")])
        let emptyRig = LayoutRig(bar: emptyHiddenBar, saved: emptySaved)
        emptyRig.note(.record)
        emptyRig.controller.move(key("x"), to: .hidden)
        emptyRig.controller.move(key("a"), to: .hidden)
        #expect(await emptyRig.settle { emptyRig.controller.lastArrangement != nil })
        #expect(emptyRig.controller.lastArrangement == LastArrangement(kind: .settings, result: .done(drags: 2)))
        #expect(emptyRig.saved?.hidden == [key("a"), key("x")])
        #expect(
            emptyRig.zones.untrimmedHistory == [
                [.alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider],
                [],
            ])
        #expect(emptyHiddenBar.untrimmedControls.isEmpty)

        // R3.c: Out-of-order controls on right-anchored 1 pt-trimmed bar -> untrims all 5 zoneControls for repair,
        // lands canonical order, and retrims to [] before finishing!
        let brokenBar = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider), .item("stray"),
            .own(.hiddenFiller), .own(.hiddenExtension), .own(.icon), .item("a"),
        ])
        brokenBar.trimsControls = true
        brokenBar.allowsControlDrags = true
        let repairRig = LayoutRig(bar: brokenBar, saved: nil)
        repairRig.zones.reflectsBarOrder = true
        repairRig.controller.repairControls()
        #expect(await repairRig.settle { repairRig.controller.lastArrangement != nil })
        #expect(repairRig.controller.lastArrangement?.kind == .repair)
        if case .done = repairRig.controller.lastArrangement?.result {
        } else {
            Issue.record(
                "Expected repair to finish .done, got \(String(describing: repairRig.controller.lastArrangement))")
        }
        #expect(repairRig.zones.untrimmedHistory == [ControlItem.zoneControls, []])
        #expect(brokenBar.untrimmedControls.isEmpty)
    }
}
