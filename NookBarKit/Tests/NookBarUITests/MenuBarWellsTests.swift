import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Settings › Menu Bar's zones (SPEC-FURL-2026-11-09-009 R1–R4) over the layout controller of slice 5's tests.
@MainActor
@Suite("Menu bar wells")
struct MenuBarWellsTests {
    private func key(_ name: String) -> ItemKey { FakeArrangeBar.key(name) }

    private func items(_ chips: [WellChip]) -> [String] {
        chips.map { chip in
            switch chip.kind {
            case .item(let key): key.text.replacingOccurrences(of: "com.example.", with: "")
            case .newItems: "new"
            case .system: "system"
            case .spacer: "spacer"
            }
        }
    }

    @Test("the wells list each zone's items left to right, New items first in Hidden (R1.a)")
    func wells() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(items(model.chips(in: .visible)) == ["a", "b"])
        #expect(items(model.chips(in: .hidden)) == ["new", "h"])
        #expect(items(model.chips(in: .alwaysHidden)) == ["x"])
    }

    @Test("without a full reading the wells hold only New items (R1.b)", .tags(.negative))
    func noReading() {
        let rig = LayoutRig()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(items(model.chips(in: .visible)).isEmpty)
        #expect(items(model.chips(in: .hidden)) == ["new"])
    }

    @Test("a dropped in Hidden queues one move (R2.a)")
    func dropInHidden() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(model.drop(WellPayload.item(key("a")), in: .hidden, before: nil))
        #expect(rig.controller.pendingEdits == [.move(key("a"), to: .hidden)])
        #expect(items(model.chips(in: .hidden)) == ["new", "a", "h"])
    }

    @Test("b dragged in front of a queues one step left (R2.b)")
    func reorder() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(model.drop(WellPayload.item(key("b")), in: .visible, before: 0))
        #expect(rig.controller.pendingEdits == [.left(key("b"))])
    }

    @Test("h dropped in Hidden, its own zone, queues nothing (R2.c)", .tags(.negative))
    func ownZone() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(!model.drop(WellPayload.item(key("h")), in: .hidden, before: nil))
        #expect(rig.controller.pendingEdits.isEmpty)
    }

    @Test("New items dropped in Visible makes Visible the zone for new items (R2.d)")
    func newItems() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(model.drop(WellPayload.newItems, in: .visible, before: nil))
        #expect(rig.settings.settings.menuBar.newItemZone == .visible)
        #expect(items(model.chips(in: .visible)).first == "new")
    }

    @Test("without Accessibility no item drop is taken and nothing is queued (R3.a)", .tags(.negative))
    func noAccessibility() {
        let rig = LayoutRig(accessibility: false)
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(!model.acceptsItems)
        #expect(!model.drop(WellPayload.item(key("a")), in: .hidden, before: nil))
        #expect(rig.controller.pendingEdits.isEmpty)
        // New items still moves: it drags nothing.
        #expect(model.drop(WellPayload.newItems, in: .alwaysHidden, before: nil))
    }

    @Test("a copy that records its drags takes no item drop", .tags(.negative))
    func recording() {
        let rig = LayoutRig(recordsDrags: true)
        // A recording copy's dragger may not post, as the app's recorder says.
        rig.dragger.canPost = false
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(!model.acceptsItems)
    }

    @Test("a spacer dropped in Hidden is added, and the pane says to ⌘-drag it into place (R4.a)")
    func spacer() {
        let rig = LayoutRig()
        rig.note()
        let store = FakeOwnItemsStore()
        var shown = 0
        let ownItems = OwnItemsController(
            store: store, makeItem: { kind, id in FakeOwnItem(kind, id: id) }, mover: FakeMover(),
            showEveryZone: { shown += 1 })
        let model = ZoneWellsModel(layout: rig.controller, ownItems: ownItems)
        #expect(model.drop(WellPayload.spacer, in: .hidden, before: nil))
        #expect(store.items.spacers.map(\.width) == [16])
        #expect(model.spacerToPlace)
        #expect(shown == 1)
    }

    @Test("a spacer dropped in Always Hidden needs no ⌘-drag (R4)", .tags(.negative))
    func spacerAlwaysHidden() {
        let rig = LayoutRig()
        let store = FakeOwnItemsStore()
        let ownItems = OwnItemsController(
            store: store, makeItem: { kind, id in FakeOwnItem(kind, id: id) }, mover: FakeMover(), showEveryZone: {})
        let model = ZoneWellsModel(layout: rig.controller, ownItems: ownItems)
        #expect(model.drop(WellPayload.spacer, in: .alwaysHidden, before: nil))
        #expect(!model.spacerToPlace)
    }

    @Test("a chip's menu moves its item as a drop would, and not without leave to drag (R8)")
    func chipMenu() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        model.move(key("a"), to: .alwaysHidden)
        model.moveLeft(key("b"))
        #expect(rig.controller.pendingEdits == [.move(key("a"), to: .alwaysHidden), .left(key("b"))])
        let refused = LayoutRig(accessibility: false)
        refused.note()
        let noAccess = ZoneWellsModel(layout: refused.controller, ownItems: nil)
        noAccess.moveRight(key("a"))
        #expect(refused.controller.pendingEdits.isEmpty)
    }

    @Test("a payload that is no item, New items or spacer is refused", .tags(.negative))
    func unknownPayload() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(!model.drop("hello", in: .hidden, before: nil))
        #expect(rig.controller.pendingEdits.isEmpty)
    }
}
