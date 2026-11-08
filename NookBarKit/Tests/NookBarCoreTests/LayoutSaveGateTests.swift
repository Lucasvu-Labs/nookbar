import Foundation
import NookBarCore
import Testing

@Suite("Layout save gate")
struct LayoutSaveGateTests {
    private let start = ContinuousClock.now

    /// A stable identity, or one known only by position when the text is not a key, so that a broken `ItemKey` fails
    /// the expectations instead of crashing the test process.
    private func stable(_ text: String) -> ItemIdentity {
        ItemKey(text: text).map(ItemIdentity.stable)
            ?? .temporary(TemporaryItemKey(bundleIdentifier: text, position: -1))
    }

    private func facts(
        _ identities: [ItemIdentity],
        changedSecondsAgo: Int = 60,
        recordingPaused: Bool = false
    ) -> LayoutSaveGate.Facts {
        LayoutSaveGate.Facts(
            identities: identities,
            recordingPaused: recordingPaused,
            itemSetChangedAt: start,
            now: start.advanced(by: .seconds(changedSecondsAgo))
        )
    }

    @Test("a settled reading of stable items and system items is recorded")
    func recordsSettledStableReading() {
        let reading: [ItemIdentity] = [
            .system(position: 0), stable("com.example.a"), .own("com.lucasvu-labs.nookbar.icon"),
        ]
        #expect(LayoutSaveGate.decide(facts(reading)) == .record)
    }

    @Test("a system item that appeared 24 s ago holds the reading until 25 s have passed", .tags(.negative))
    func systemItemUnsettles() {
        let before = ItemSetSignature([stable("com.example.a")])
        let after = ItemSetSignature([stable("com.example.a"), .system(position: 1)])
        #expect(before != after)
        let reading: [ItemIdentity] = [stable("com.example.a"), .system(position: 1)]
        #expect(LayoutSaveGate.decide(facts(reading, changedSecondsAgo: 24)) == .hold([.unsettled]))
        #expect(LayoutSaveGate.decide(facts(reading, changedSecondsAgo: 25)) == .record)
    }

    @Test("an item known only by position while recording is paused holds with both reasons", .tags(.negative))
    func holdsWithEveryReason() {
        let reading: [ItemIdentity] = [
            stable("com.example.a"), .temporary(TemporaryItemKey(bundleIdentifier: "com.x", position: 1)),
        ]
        #expect(
            LayoutSaveGate.decide(facts(reading, recordingPaused: true)) == .hold([.temporaryItems, .recordingPaused]))
    }

    @Test("a title that changes gives a new key, so the reading holds for 25 s after the change", .tags(.negative))
    func changingTitle() {
        let read = { (title: String) in
            ItemIdentity.identities(of: [
                ItemReading(bundleIdentifier: "com.example.stats", title: title),
                ItemReading(bundleIdentifier: "com.example.stats", title: "CPU"),
            ])
        }
        let before = read("3 GB")
        let after = read("4 GB")
        #expect(before[0].stableKey?.text == "com.example.stats/3 GB")
        #expect(after[0].stableKey?.text == "com.example.stats/4 GB")
        #expect(ItemSetSignature(before) != ItemSetSignature(after))
        #expect(LayoutSaveGate.decide(facts(after, changedSecondsAgo: 10)) == .hold([.unsettled]))
        #expect(LayoutSaveGate.decide(facts(after, changedSecondsAgo: 25)) == .record)
    }

    @Test("each other condition holds the reading on its own", .tags(.negative))
    func eachCondition() {
        let reading = [stable("com.example.a")]
        var missing = facts(reading)
        missing.ownItemsFound = false
        #expect(LayoutSaveGate.decide(missing) == .hold([.ownItemsMissing]))
        var partial = facts(reading)
        partial.readingIsComplete = false
        #expect(LayoutSaveGate.decide(partial) == .hold([.incompleteReading]))
        var hidden = facts(reading)
        hidden.mainMenuBarOnScreen = false
        #expect(LayoutSaveGate.decide(hidden) == .hold([.menuBarHidden]))
        var arranging = facts(reading)
        arranging.isArranging = true
        #expect(LayoutSaveGate.decide(arranging) == .hold([.arranging]))
    }

    @Test("a reading taken while a zone was collapsed holds, since that zone's items are out of it", .tags(.negative))
    func zonesCollapsed() {
        var collapsed = facts([stable("com.example.a")])
        collapsed.zonesCollapsed = true
        #expect(LayoutSaveGate.decide(collapsed) == .hold([.zonesCollapsed]))
        #expect(
            LayoutSaveGate.Decision.hold([.unsettled, .zonesCollapsed, .ownItemsMissing]).logDescription
                == "hold: ownItemsMissing, zonesCollapsed, unsettled")
    }

    @Test("the decision reads as case names, the reasons in their order")
    func logDescription() {
        #expect(LayoutSaveGate.Decision.record.logDescription == "record")
        #expect(
            LayoutSaveGate.Decision.hold([.unsettled, .temporaryItems, .menuBarHidden]).logDescription
                == "hold: temporaryItems, menuBarHidden, unsettled")
    }

    @Test("the signature counts stable keys, NookBar's items, system items and items known only by position")
    func signature() throws {
        let key = try #require(ItemKey(text: "com.example.a"))
        let signature = ItemSetSignature([
            stable("com.example.a"), .own("com.lucasvu-labs.nookbar.icon"), .system(position: 2),
            .temporary(TemporaryItemKey(bundleIdentifier: nil, position: 3)),
        ])
        #expect(signature.stableKeys == [key])
        #expect(signature.ownIdentifiers == ["com.lucasvu-labs.nookbar.icon"])
        #expect(signature.systemItems == 1)
        #expect(signature.temporaryItems == 1)
    }
}
