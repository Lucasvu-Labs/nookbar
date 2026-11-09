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
}
