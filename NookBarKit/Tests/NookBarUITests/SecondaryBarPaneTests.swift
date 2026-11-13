import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// What Settings › Secondary Bar and Widgets say and offer (R5, R6, R7, R10).
@MainActor
@Suite("Secondary bar pane")
struct SecondaryBarPaneTests {
    @Test("a member that cannot join a group says why, Accessibility first (R6.b)", .tags(.negative))
    func refusals() {
        #expect(OwnItemsController.Refusal.noAccessibility.text.contains("Accessibility"))
        #expect(OwnItemsController.Refusal.recording.text.contains("records"))
        #expect(OwnItemsController.Refusal.inAnotherGroup.text.contains("group"))
        #expect(OwnItemsController.Refusal.cannotPost.text.contains("macOS"))
        #expect(!OwnItemsController.Refusal.notMovable.text.isEmpty)
        #expect(OwnItemsController.Refusal.cannotPlan.text.contains("place"))
        #expect(OwnItemsController.Refusal.noAccessibility.offersSettings)
        #expect(!OwnItemsController.Refusal.inAnotherGroup.offersSettings)
    }

    @Test(
        "Spacers offer 8, 16, 24 and 32 pt, and Widgets the five actions this build runs (R5, R10; R11 of slice 8; R2.b of SPEC-FURL-2026-11-13-004)"
    )
    func choices() {
        #expect(SecondaryBarPane.spacerWidths == [8, 16, 24, 32])
        #expect(WidgetsPane.actions == [.toggleHidden, .secondaryBar, .quickSearch, .focusMode, .settings])
        #expect(
            WidgetsPane.actions.map(\.title) == [
                "Show or Hide Hidden Items", "Secondary Bar", "Quick Search", "Focus Mode", "Settings",
            ])
        #expect(WidgetsPane.symbols == Widget.symbols)
    }

    @Test("the add list of a group comes from the last reading that placed every zone, with the apps that run (R6.e)")
    func candidates() {
        let store = FakeOwnItemsStore()
        let own = OwnItemsController(
            store: store, makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let rig = SecondaryBarControllerTests.Rig()
        rig.noteFullReading()
        #expect(rig.controller.running == BarFixture.running)
        let keys = own.candidates(in: rig.controller.lastFullReading, running: rig.controller.running).map(\.key)
        #expect(keys == [BarFixture.key("x"), BarFixture.key("h1"), BarFixture.key("h2"), BarFixture.key("a")])
    }

    @Test("a group's member is named by its app from the last reading, or by its key when its app is not running")
    func memberNames() {
        let reading = BarFixture.reading()
        #expect(GroupRow.name(of: BarFixture.key("h1"), in: reading) == "H1")
        #expect(GroupRow.name(of: BarFixture.key("gone"), in: reading) == "com.example.gone")
        #expect(GroupRow.name(of: ItemKey(text: "com.example.stats/CPU")!, in: nil) == "com.example.stats – CPU")
    }
}
