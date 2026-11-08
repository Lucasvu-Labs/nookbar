import Foundation
import NookBarCore
import Testing

/// Items macOS does not let move (HIDE-12, R5).
@Suite("Locked items")
struct LockedItemTests {
    private let ah = ItemIdentity.own(ControlItem.alwaysHiddenDivider.identifier)
    private let hd = ItemIdentity.own(ControlItem.hiddenDivider.identifier)
    private let icon = ItemIdentity.own(ControlItem.icon.identifier)

    /// A reading as macOS 26 lists it: Control Center's clock and Control Center items with their identifiers, and
    /// another app's item titled Clock.
    private var macOS26: [ItemIdentity] {
        ItemIdentity.identities(of: [
            ItemReading(bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.clock"),
            ItemReading(bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.controlcenter"),
            ItemReading(bundleIdentifier: "com.example.clockapp", title: "Clock"),
        ])
    }

    @Test("the clock and Control Center that Control Center lists on macOS 26, and system items, are locked")
    func locked() throws {
        let identities = macOS26
        try #require(identities.count == 3)
        #expect(LockedItems.isLocked(identities[0]))
        #expect(LockedItems.isLocked(identities[1]))
        #expect(LockedItems.isLocked(.system(position: 4)))
    }

    @Test("another app's item titled Clock is not locked, nor NookBar's own items", .tags(.negative))
    func notLocked() throws {
        let identities = macOS26
        try #require(identities.count == 3)
        #expect(!LockedItems.isLocked(identities[2]))
        #expect(!LockedItems.isLocked(icon))
        let key = try #require(ItemKey(text: "com.example.app/com.apple.menuextra.clock"))
        #expect(!LockedItems.isLocked(.stable(key)))
    }

    @Test("the planner plans no move for a locked item, even when the target puts it in Hidden")
    func neverMoved() throws {
        let identities = macOS26
        try #require(identities.count == 3)
        let clock = try #require(identities[0].stableKey)
        let other = try #require(identities[2].stableKey)
        let current = [ah, hd, icon, identities[0], identities[2]]
        let moves = try ArrangementPlanner.moves(
            from: current, to: Arrangement(visible: [other], hidden: [clock]), zonesShown: true
        ).get()
        #expect(moves.allSatisfy { $0.item != clock })
        #expect(try ArrangementPlanner.read(current, zonesShown: true).get() == Arrangement(visible: [other]))
    }
}
