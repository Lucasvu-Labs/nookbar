import Foundation
import NookBarCore
import Testing

/// Items macOS does not let move (HIDE-12, R5).
@Suite("Locked items")
struct LockedItemTests {
    private let ah = ItemIdentity.own(ControlItem.alwaysHiddenDivider.identifier)
    private let hd = ItemIdentity.own(ControlItem.hiddenDivider.identifier)
    private let icon = ItemIdentity.own(ControlItem.icon.identifier)

    /// Control Center's clock and Control Center items with their identifiers, as Control Center has listed them since
    /// macOS 26, and another app's item titled Clock, named by macOS 27's rules.
    private var systemItemsReading: [ItemIdentity] {
        ItemIdentity.identities(
            of: [
                ItemReading(bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.clock"),
                ItemReading(
                    bundleIdentifier: "com.apple.controlcenter", identifier: "com.apple.menuextra.controlcenter"),
                ItemReading(bundleIdentifier: "com.example.clockapp", title: "Clock"),
            ], macOS26: false)
    }

    @Test("the clock and Control Center that Control Center lists on macOS 26, and system items, are locked")
    func locked() throws {
        let identities = systemItemsReading
        try #require(identities.count == 3)
        #expect(LockedItems.isLocked(identities[0], macOS26: false))
        #expect(LockedItems.isLocked(identities[1], macOS26: false))
        #expect(LockedItems.isLocked(.system(position: 4), macOS26: false))
    }

    @Test("another app's item titled Clock is not locked, nor NookBar's own items", .tags(.negative))
    func notLocked() throws {
        let identities = systemItemsReading
        try #require(identities.count == 3)
        #expect(!LockedItems.isLocked(identities[2], macOS26: false))
        #expect(!LockedItems.isLocked(icon, macOS26: false))
        let key = try #require(ItemKey(text: "com.example.app/com.apple.menuextra.clock"))
        #expect(!LockedItems.isLocked(.stable(key), macOS26: false))
    }

    @Test("the planner plans no move for a locked item, even when the target puts it in Hidden")
    func neverMoved() throws {
        let identities = systemItemsReading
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

    @Test("R4: Control Center's only item without an identifier is locked on macOS 26 alone")
    func controlCenterAloneIsLockedOnMacOS26Only() throws {
        let alone = [ItemReading(bundleIdentifier: "com.apple.controlcenter")]
        let on26 = try #require(ItemIdentity.identities(of: alone, macOS26: true).first)
        #expect(LockedItems.isLocked(on26, macOS26: true))
        let on27 = try #require(ItemIdentity.identities(of: alone, macOS26: false).first)
        #expect(!LockedItems.isLocked(on27, macOS26: false))
    }

    @Test("R3: a lock never depends on a localized description, on macOS 27", .tags(.negative))
    func noLockByDescription() {
        let key = ItemKey(bundleIdentifier: "com.apple.controlcenter", name: "Control Center")
        #expect(key.map { LockedItems.isLocked(.stable($0), macOS26: false) } == false)
    }
}
