import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// What Settings › Menu Bar's arrangement says (R4, R9): its notices and their words, on the fake bar.
@Suite("Arrangement section")
struct ArrangementSectionTests {
    @Test("with Accessibility missing, the arrangement says so first (R1.c, PERM-04)")
    func needsAccessibility() {
        let rig = LayoutRig(accessibility: false)
        rig.note(.record)
        #expect(rig.controller.notices == [.needsAccessibility])
        #expect(LayoutController.Notice.needsAccessibility.text.contains("Accessibility"))
    }

    @Test(
        "with Accessibility allowed but no leave from macOS to post events, the arrangement says so, not that Accessibility is missing (PERM-04)",
        .tags(.negative))
    func cannotPost() {
        let rig = LayoutRig()
        rig.dragger.canPost = false
        rig.note(.record)
        #expect(rig.controller.notices == [.cannotPost])
        let text = LayoutController.Notice.cannotPost.text
        #expect(text.contains("post"))
        #expect(!text.contains("needs Accessibility"))
    }

    @Test("a copy that records its drags says so, and asks for no permission (R7)")
    func recordsDrags() {
        let rig = LayoutRig(recordsDrags: true)
        rig.dragger.canPost = false
        rig.note(.record)
        #expect(rig.controller.notices == [.recordsDrags])
        #expect(LayoutController.Notice.recordsDrags.text.contains("records"))
    }

    @Test("an unsettled layout offers Restore and Keep This Layout (R4)")
    func unsettled() {
        let bar = FakeArrangeBar.standard()
        bar.slots.swapAt(7, 8)
        let rig = LayoutRig(bar: bar, settings: NookBarSettings(layoutUnsettled: true))
        rig.note(.hold([.recordingPaused]))
        #expect(rig.controller.notices == [.unsettled])
        #expect(LayoutController.Notice.unsettled.text.contains("Keep This Layout"))
    }

    @Test("a refused or failed run says why; a run that reached its arrangement says nothing")
    func results() async {
        let rig = LayoutRig()
        rig.note(.record)
        rig.conditions.current = DragConditions(zoomOn: true)
        rig.controller.move(FakeArrangeBar.key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(
            rig.controller.notices == [
                .result(LastArrangement(kind: .settings, result: .refused(.blocked(.zoom))))
            ])
        #expect(rig.controller.notices.first?.text == "NookBar did not move items: Zoom is on.")
        rig.conditions.current = DragConditions()
        rig.controller.move(FakeArrangeBar.key("a"), to: .hidden)
        #expect(await rig.settle { rig.controller.lastArrangement?.result == .done(drags: 1) })
        #expect(rig.controller.notices.isEmpty)
    }

    @Test("a run under way says how far it is")
    func running() {
        #expect(LayoutController.Notice.running(.settings, moved: 0, of: 3).text == "Moving 1 of 3…")
        #expect(LayoutController.Notice.running(.settings, moved: 0, of: 0).text == "Getting ready to move items…")
    }

    @Test("every reason has its own words, and a run that reached its arrangement has none", .tags(.negative))
    func reasons() {
        let reasons: [ArrangeReason] =
            [
                .noAccessibility, .temporaryItems, .incompleteReading, .menuBarMoving, .noLayout, .notFound,
                .notReached, .interrupted, .controlsMissing, .locked, .modeOn, .cancelled,
            ] + DragBlock.allCases.map(ArrangeReason.blocked)
        let texts = reasons.map(\.explanation)
        #expect(texts.allSatisfy { !$0.isEmpty })
        #expect(Set(texts).count == texts.count)
        #expect(ArrangeResult.done(drags: 2).explanation.isEmpty)
        #expect(Zone.allCases.map(\.title) == ["Visible", "Hidden", "Always Hidden"])
        #expect(
            [ArrangeReason.locked, .modeOn, .cancelled].map(\.name) == ["locked", "mode-on", "cancelled"])
    }

    @Test("a mode's notice takes the place of the unsettled one, and a profile switch says where it goes (R6, R10)")
    func modeNotices() {
        #expect(LayoutController.Notice.mode(.focusMode).text.contains("Focus Mode"))
        #expect(LayoutController.Notice.mode(.cleanSetup).text.contains("Clean Setup"))
        #expect(LayoutController.Notice.movedBack("Work").text.contains("“Work”"))
        #expect(LayoutController.Notice.locked("Work").text.contains("“Work”"))
        #expect(
            LayoutController.Notice.switching(to: "Work", moved: 1, of: 3).text == "Switching to “Work”: moving 2 of 3…"
        )
    }
}
