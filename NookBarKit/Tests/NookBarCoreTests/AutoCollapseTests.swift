import NookBarCore
import Testing

/// When a zone the user opened closes on its own (HIDE-04, R6).
@Suite("Auto-collapse")
struct AutoCollapseTests {
    @Test("with the pointer off the menu bar, no menu open and no rule holding it, the zone collapses")
    func collapses() {
        #expect(AutoCollapse.decide(pointerInMenuBar: false, menuOpen: false, pinned: false) == .collapse)
    }

    @Test("the pointer in the bar, an open menu or a rule's hold make it ask again in 2 s", .tags(.negative))
    func waits() {
        #expect(AutoCollapse.decide(pointerInMenuBar: true, menuOpen: false, pinned: false) == .wait(.seconds(2)))
        #expect(AutoCollapse.decide(pointerInMenuBar: false, menuOpen: true, pinned: false) == .wait(.seconds(2)))
        #expect(AutoCollapse.decide(pointerInMenuBar: false, menuOpen: false, pinned: true) == .wait(.seconds(2)))
    }

    @Test("the delay is 5 s by default and kept within 1 to 60 s", .tags(.negative))
    func delay() {
        #expect(AutoCollapse.defaultDelay == 5)
        #expect(AutoCollapse.clamped(999) == 60)
        #expect(AutoCollapse.clamped(0) == 1)
        #expect(AutoCollapse.clamped(-3) == 1)
        #expect(AutoCollapse.clamped(10) == 10)
    }
}
