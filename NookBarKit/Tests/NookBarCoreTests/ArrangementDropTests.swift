import Foundation
import NookBarCore
import Testing

@Suite("Arrangement drops")
struct ArrangementDropTests {
    private static func key(_ name: String) -> ItemKey {
        guard let key = ItemKey(text: "com.example." + name) else { preconditionFailure(name) }
        return key
    }

    private let a = Self.key("a")
    private let b = Self.key("b")
    private let c = Self.key("c")
    private let h1 = Self.key("h1")
    private let x = Self.key("x")

    private var arrangement: Arrangement {
        Arrangement(visible: [a, b, c], hidden: [h1], alwaysHidden: [x])
    }

    @Test("a Visible item dropped in Hidden moves there (R2.a)")
    func toHidden() {
        #expect(ArrangementDrop.edits(moving: a, to: .hidden, at: nil, in: arrangement) == [.move(a, to: .hidden)])
    }

    @Test("c dragged in front of a in Visible takes two steps left (R2.b)")
    func reorderLeft() {
        let place = ArrangementDrop.place(before: 0, among: [a, b, c], moving: c)
        #expect(place == 0)
        #expect(ArrangementDrop.edits(moving: c, to: .visible, at: place, in: arrangement) == [.left(c), .left(c)])
    }

    @Test("a dragged after the last item of Visible takes two steps right")
    func reorderRight() {
        let place = ArrangementDrop.place(before: nil, among: [a, b, c], moving: a)
        #expect(place == 2)
        #expect(ArrangementDrop.edits(moving: a, to: .visible, at: place, in: arrangement) == [.right(a), .right(a)])
    }

    @Test("a dropped in front of c lands right of b: one step")
    func inFrontOfLater() {
        let place = ArrangementDrop.place(before: 2, among: [a, b, c], moving: a)
        #expect(place == 1)
        #expect(ArrangementDrop.edits(moving: a, to: .visible, at: place, in: arrangement) == [.right(a)])
    }

    @Test("h1 dropped in Visible in front of b moves there and one step right")
    func intoVisible() {
        let place = ArrangementDrop.place(before: 1, among: [a, b, c], moving: h1)
        #expect(place == 1)
        #expect(
            ArrangementDrop.edits(moving: h1, to: .visible, at: place, in: arrangement) == [
                .move(h1, to: .visible), .right(h1),
            ])
    }

    @Test("an item dropped in its own zone, or in its own place, changes nothing (R2.c)", .tags(.negative))
    func noChange() {
        #expect(ArrangementDrop.edits(moving: h1, to: .hidden, at: nil, in: arrangement).isEmpty)
        #expect(ArrangementDrop.edits(moving: x, to: .alwaysHidden, at: 0, in: arrangement).isEmpty)
        let place = ArrangementDrop.place(before: 2, among: [a, b, c], moving: b)
        #expect(ArrangementDrop.edits(moving: b, to: .visible, at: place, in: arrangement).isEmpty)
    }

    @Test("a key the arrangement does not hold gives no edit", .tags(.negative))
    func unknownKey() {
        #expect(ArrangementDrop.edits(moving: Self.key("gone"), to: .hidden, at: nil, in: arrangement).isEmpty)
    }

    @Test("reordering inside Hidden and Always hidden generates left/right edits and preserves ordering (SPEC-5 R3.a)")
    func reorderHiddenAndAlwaysHidden() {
        let multi = Arrangement(
            visible: [a, b], hidden: [h1, Self.key("h2")], alwaysHidden: [x, Self.key("x2")])
        let h2 = Self.key("h2")
        let x2 = Self.key("x2")
        let placeH2 = ArrangementDrop.place(before: 0, among: multi.hidden, moving: h2)
        #expect(ArrangementDrop.edits(moving: h2, to: .hidden, at: placeH2, in: multi) == [.left(h2)])
        #expect(multi.applying(.left(h2)).hidden == [h2, h1])

        let placeX = ArrangementDrop.place(before: nil, among: multi.alwaysHidden, moving: x)
        #expect(ArrangementDrop.edits(moving: x, to: .alwaysHidden, at: placeX, in: multi) == [.right(x)])
        #expect(multi.applying(.right(x)).alwaysHidden == [x2, x])

        let crossPlace = ArrangementDrop.place(before: 1, among: multi.hidden, moving: a)
        #expect(
            ArrangementDrop.edits(moving: a, to: .hidden, at: crossPlace, in: multi) == [
                .move(a, to: .hidden), .right(a),
            ])
        #expect(multi.applying([.move(a, to: .hidden), .right(a)]).hidden == [h1, a, h2])
    }

    @Test("a new own-item key dropped from WellPalette inserts at the exact slot before a full scan (SPEC-001 R1.a)")
    func newOwnItemDropFromPalette() {
        let spacerKey = ItemKey.ownItem(
            .spacer, id: UUID(uuidString: "6B1E0C2A-4F4D-4E0B-9C5A-2D3E4F506172")!)
        let base = Arrangement(visible: [a, b])
        let place = ArrangementDrop.place(before: 1, among: base.visible, moving: spacerKey)
        #expect(place == 1)
        let edits = ArrangementDrop.edits(moving: spacerKey, to: .visible, at: place, in: base)
        #expect(edits == [ArrangementEdit.move(spacerKey, to: .visible), .right(spacerKey)])
        #expect(base.applying(edits).visible == [a, spacerKey, b])
    }
}
