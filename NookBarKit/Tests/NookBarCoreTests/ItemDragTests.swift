import Foundation
import NookBarCore
import Testing

/// Where a planned move starts and ends (R1, R2, INV2, D4). macOS drops a ⌘-dragged item beside the item under the
/// pointer, on the side of that item's middle the pointer is on (S0 G2); `drop(_:in:)` plays that rule over the frames
/// NookBar's own items have in AppKit and the others in Accessibility.
@Suite("Item drags")
struct ItemDragTests {
    private static let nookBar = "com.lucasvu-labs.nookbar"

    private enum Entry {
        case item(String, x: Double, width: Double)
        case own(ControlItem, x: Double, width: Double)
    }

    /// The bar left to right: another app's item in Always hidden, the always-hidden pair, an item in Hidden, the hidden
    /// pair, the icon and two visible items. Accessibility gives NookBar's divider 1 pt and its extension 0 pt, as their
    /// lengths are while every zone shows.
    private static let standard: [Entry] = [
        .item("x", x: 1800, width: 24),
        .own(.alwaysHiddenDivider, x: 1830, width: 1), .own(.alwaysHiddenExtension, x: 1847, width: 0),
        .item("h1", x: 1870, width: 24),
        .own(.hiddenDivider, x: 1900, width: 1), .own(.hiddenExtension, x: 1917, width: 0),
        .own(.icon, x: 1940, width: 24),
        .item("a", x: 1970, width: 24), .item("b", x: 2000, width: 30),
    ]

    /// AppKit's frames of NookBar's own items in `standard`: each item's length plus 16 pt (finding 18).
    private static let spans: [ControlItem: ClosedRange<Double>] = [
        .alwaysHiddenDivider: 1830...1847, .alwaysHiddenExtension: 1847...1863, .hiddenDivider: 1900...1917,
        .hiddenExtension: 1917...1933, .icon: 1940...1964,
    ]

    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(text: "com.example." + name))
    }

    private func reading(_ entries: [Entry]) -> MenuBarReading {
        let items = entries.map { entry -> ScannedItem in
            switch entry {
            case .item(let name, let x, let width):
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: "com.example." + name,
                        frame: ScreenRect(x: x, y: 3.5, width: width, height: 24)),
                    appName: name)
            case .own(let control, let x, let width):
                ScannedItem(
                    reading: ItemReading(
                        bundleIdentifier: Self.nookBar, identifier: control.identifier,
                        frame: ScreenRect(x: x, y: 3.5, width: width, height: 24)),
                    appName: "NookBar")
            }
        }
        let scan = MenuBarScan(
            trusted: true,
            apps: [
                AppScan(
                    target: ScanTarget(processIdentifier: 1, bundleIdentifier: Self.nookBar, name: "NookBar"),
                    outcome: .read)
            ],
            items: items)
        return MenuBarReading(scan: scan, readAt: .now, readDate: Date())
    }

    /// The bar's identities after macOS drops the item under `points.start` beside the item under `points.end`.
    private func drop(_ points: DragPoints, in reading: MenuBarReading, spans: [ControlItem: ClosedRange<Double>])
        -> [ItemIdentity]
    {
        func span(_ index: Int) -> ClosedRange<Double> {
            if let control = ControlItem(reading.identities[index]), let span = spans[control] {
                return span
            }
            let frame = reading.items[index].reading.frame
            return frame.minX...frame.maxX
        }
        var order = Array(reading.identities.indices)
        guard let dragged = order.first(where: { span($0).contains(points.start.x) }) else { return [] }
        order.removeAll { $0 == dragged }
        guard let under = order.first(where: { span($0).contains(points.end.x) }) else { return [] }
        let place =
            unwrapped(order.firstIndex(of: under))
            + (points.end.x >= (span(under).lowerBound + span(under).upperBound) / 2 ? 1 : 0)
        order.insert(dragged, at: place)
        return order.map { reading.identities[$0] }
    }

    /// Whether each divider still touches its extension in `identities`.
    private func pairsTouch(_ identities: [ItemIdentity]) -> Bool {
        [Zone.alwaysHidden, .hidden].allSatisfy { zone in
            guard let divider = identities.firstIndex(of: .own(unwrapped(ControlItem.divider(of: zone)).identifier)),
                let extensionIndex = identities.firstIndex(
                    of: .own(unwrapped(ControlItem.extensionItem(of: zone)).identifier))
            else { return false }
            return abs(divider - extensionIndex) == 1
        }
    }

    @Test("coming from the left onto another app's item, the drop is three quarters across it")
    func fromTheLeftOntoAnItem() throws {
        let reading = reading(Self.standard)
        let move = ItemMove(item: key("x"), after: .item(key("h1")))
        let points = try #require(ItemDrag.points(for: move, in: reading, ownSpans: Self.spans))
        #expect(points == DragPoints(start: ScreenPoint(x: 1812, y: 15.5), end: ScreenPoint(x: 1888, y: 15.5)))
        let dropped = drop(points, in: reading, spans: Self.spans)
        #expect(dropped.firstIndex(of: .stable(key("x"))) == dropped.firstIndex(of: .stable(key("h1"))).map { $0 + 1 })
    }

    @Test(
        "onto the icon or an item, rightward drags clear into the next non-zone item while leftward keeps 0.75 (SPEC-007 R2.a)"
    )
    func ontoTheIcon() throws {
        let reading = reading(Self.standard)
        let fromRight = try #require(
            ItemDrag.points(for: ItemMove(item: key("b"), after: .control(.icon)), in: reading, ownSpans: Self.spans))
        #expect(fromRight.end == ScreenPoint(x: 1958, y: 15.5))
        let fromLeft = try #require(
            ItemDrag.points(for: ItemMove(item: key("h1"), after: .control(.icon)), in: reading, ownSpans: Self.spans))
        // `a` sits at 1970...1994 right after `icon`: 0.25 across `a` = 1976 clears `icon`'s right edge (1964).
        #expect(fromLeft.end == ScreenPoint(x: 1976, y: 15.5))
        let dropped = drop(fromLeft, in: reading, spans: Self.spans)
        #expect(
            dropped.firstIndex(of: .stable(key("h1")))
                == dropped.firstIndex(of: .own(ControlItem.icon.identifier)).map { $0 + 1 })

        // Rightward onto an item (`a` at 1970...1994, followed by `b` at 2000...2030) also clears into 0.25 of `b` (2007.5).
        let rightwardAfterA = try #require(
            ItemDrag.points(for: ItemMove(item: key("h1"), after: .item(key("a"))), in: reading, ownSpans: Self.spans))
        #expect(rightwardAfterA.end == ScreenPoint(x: 2007.5, y: 15.5))
        let droppedAfterA = drop(rightwardAfterA, in: reading, spans: Self.spans)
        #expect(
            droppedAfterA.firstIndex(of: .stable(key("h1")))
                == droppedAfterA.firstIndex(of: .stable(key("a"))).map { $0 + 1 })
    }

    @Test("after a divider's pair, the drop is a quarter across the item right of the pair, from either side")
    func afterAPair() throws {
        let reading = reading(Self.standard)
        for item in ["x", "a"] {
            let move = ItemMove(item: key(item), after: .control(.alwaysHiddenDivider))
            let points = try #require(ItemDrag.points(for: move, in: reading, ownSpans: Self.spans))
            #expect(points.end == ScreenPoint(x: 1876, y: 15.5))
            let dropped = drop(points, in: reading, spans: Self.spans)
            let pairEnd = dropped.firstIndex(of: .own(ControlItem.alwaysHiddenExtension.identifier))
            #expect(dropped.firstIndex(of: .stable(key(item))) == pairEnd.map { $0 + 1 })
            #expect(pairsTouch(dropped))
        }
    }

    @Test("into an empty Hidden, the drop is a quarter across the hidden pair's left item as AppKit frames it")
    func intoAnEmptyHidden() throws {
        var entries = Self.standard
        entries.remove(at: 3)
        let reading = reading(entries)
        let move = ItemMove(item: key("x"), after: .control(.alwaysHiddenDivider))
        let points = try #require(ItemDrag.points(for: move, in: reading, ownSpans: Self.spans))
        #expect(points.end == ScreenPoint(x: 1904.25, y: 15.5))
        let dropped = drop(points, in: reading, spans: Self.spans)
        #expect(dropped.firstIndex(of: .stable(key("x"))) == 2)
        #expect(pairsTouch(dropped))
        #expect(ItemDrag.landed(move, in: self.reading(order: dropped, from: entries)))
    }

    @Test("with no anchor, the drop is a quarter across the leftmost item")
    func farLeft() throws {
        let reading = reading(Self.standard)
        let points = try #require(
            ItemDrag.points(for: ItemMove(item: key("a"), after: nil), in: reading, ownSpans: Self.spans))
        #expect(points.end == ScreenPoint(x: 1806, y: 15.5))
        #expect(drop(points, in: reading, spans: Self.spans).first == .stable(key("a")))
    }

    @Test("a pair with its extension left of its divider counts from its right item, the divider")
    func pairEitherWayRound() throws {
        let entries: [Entry] = [
            .item("x", x: 1800, width: 24),
            .own(.alwaysHiddenExtension, x: 1830, width: 0), .own(.alwaysHiddenDivider, x: 1846, width: 1),
            .item("h1", x: 1870, width: 24),
            .own(.hiddenDivider, x: 1900, width: 1), .own(.hiddenExtension, x: 1917, width: 0),
            .own(.icon, x: 1940, width: 24),
        ]
        let spans: [ControlItem: ClosedRange<Double>] = [
            .alwaysHiddenExtension: 1830...1846, .alwaysHiddenDivider: 1846...1863, .hiddenDivider: 1900...1917,
            .hiddenExtension: 1917...1933, .icon: 1940...1964,
        ]
        let reading = reading(entries)
        let move = ItemMove(item: key("x"), after: .control(.alwaysHiddenDivider))
        let points = try #require(ItemDrag.points(for: move, in: reading, ownSpans: spans))
        #expect(points.end == ScreenPoint(x: 1876, y: 15.5))
        let dropped = drop(points, in: reading, spans: spans)
        #expect(dropped.firstIndex(of: .stable(key("x"))) == 2)
        #expect(pairsTouch(dropped))
    }

    @Test("no drop ever lands between a divider and its extension (INV2)")
    func neverSplitsAPair() {
        let reading = reading(Self.standard)
        let anchors: [ItemMove.Anchor?] = [
            nil, .item(key("x")), .item(key("h1")), .item(key("a")), .item(key("b")),
            .control(.alwaysHiddenDivider), .control(.hiddenDivider), .control(.icon),
        ]
        for name in ["x", "h1", "a", "b"] {
            for anchor in anchors where anchor != .item(key(name)) {
                let move = ItemMove(item: key(name), after: anchor)
                guard let points = ItemDrag.points(for: move, in: reading, ownSpans: Self.spans) else { continue }
                let dropped = drop(points, in: reading, spans: Self.spans)
                #expect(pairsTouch(dropped), "\(name) after \(String(describing: anchor))")
                #expect(ItemDrag.landed(move, in: self.reading(order: dropped, from: Self.standard)))
            }
        }
    }

    @Test("an item already right after its anchor, or missing from the reading, gives no drag", .tags(.negative))
    func noDrag() {
        let reading = reading(Self.standard)
        #expect(ItemDrag.landed(ItemMove(item: key("h1"), after: .control(.alwaysHiddenDivider)), in: reading))
        #expect(
            ItemDrag.points(for: ItemMove(item: key("h1"), after: .control(.alwaysHiddenDivider)), in: reading) == nil)
        #expect(ItemDrag.points(for: ItemMove(item: key("gone"), after: .control(.icon)), in: reading) == nil)
        #expect(ItemDrag.points(for: ItemMove(item: key("a"), after: .item(key("gone"))), in: reading) == nil)
        #expect(!ItemDrag.landed(ItemMove(item: key("a"), after: .control(.alwaysHiddenDivider)), in: reading))
    }

    @Test(
        "landed accepts intervening non-planner items (system/locked), treats own groups as planner slots, and rejects split pairs or wrong side (SPEC-001 R1.c)"
    )
    func landedWithNonPlannerItemsAndBrokenPairs() {
        let groupUUID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let groupID = OwnItemKind.group.identifier(groupUUID)
        let groupKey = ItemKey.ownItem(.group, id: groupUUID)
        let scanItems = [
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.apple.MenuBarAgent",
                    frame: ScreenRect(x: 1760, y: 3.5, width: 28, height: 24)),
                appName: "MenuBarAgent"),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.example.x",
                    frame: ScreenRect(x: 1795, y: 3.5, width: 24, height: 24)),
                appName: "x"),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: Self.nookBar, identifier: ControlItem.alwaysHiddenDivider.identifier,
                    frame: ScreenRect(x: 1830, y: 3.5, width: 1, height: 24)),
                appName: "NookBar"),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: Self.nookBar, identifier: ControlItem.hiddenDivider.identifier,
                    frame: ScreenRect(x: 1900, y: 3.5, width: 1, height: 24)),
                appName: "NookBar"),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: Self.nookBar, identifier: ControlItem.icon.identifier,
                    frame: ScreenRect(x: 1940, y: 3.5, width: 24, height: 24)),
                appName: "NookBar"),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.apple.MenuBarAgent",
                    frame: ScreenRect(x: 1970, y: 3.5, width: 24, height: 24)),
                appName: "MenuBarAgent"),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: Self.nookBar, identifier: groupID,
                    frame: ScreenRect(x: 2000, y: 3.5, width: 12, height: 24)),
                appName: "NookBar"),
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.example.a",
                    frame: ScreenRect(x: 2035, y: 3.5, width: 24, height: 24)),
                appName: "a"),
        ]
        let compactReading = MenuBarReading(
            scan: MenuBarScan(
                trusted: true,
                apps: [
                    AppScan(
                        target: ScanTarget(processIdentifier: 1, bundleIdentifier: Self.nookBar, name: "NookBar"),
                        outcome: .read)
                ],
                items: scanItems),
            readAt: .now, readDate: Date())
        // System item at index 0 before `x`, extensions omitted in test reading -> `after: nil` is landed.
        #expect(ItemDrag.landed(ItemMove(item: key("x"), after: nil), in: compactReading))
        // System item right after `icon` before `groupKey` -> `groupKey` after `.control(.icon)` is landed.
        #expect(ItemDrag.landed(ItemMove(item: groupKey, after: .control(.icon)), in: compactReading))
        // Negative (SPEC-001 R1.c): `a` sits AFTER `groupKey`, so `a` with `after: .control(.icon)` is NOT landed!
        #expect(!ItemDrag.landed(ItemMove(item: key("a"), after: .control(.icon)), in: compactReading))
        // `a` with `after: .item(groupKey)` IS landed, and dragging `x` after `groupKey` uses `ownItemSpans` when provided.
        #expect(ItemDrag.landed(ItemMove(item: key("a"), after: .item(groupKey)), in: compactReading))
        let ownDrag = ItemDrag.points(
            for: ItemMove(item: groupKey, after: nil), in: compactReading,
            ownItemSpans: [groupKey: 1998...2026])
        #expect(ownDrag?.start.x == 2012)
        // Negative: `x` sits left of `icon` (`index < anchor`), never landed for `after: .control(.icon)`.
        #expect(!ItemDrag.landed(ItemMove(item: key("x"), after: .control(.icon)), in: compactReading))

        // Negative: an item wedged between hiddenDivider and hiddenExtension splits the pair and is not landed.
        let splitEntries: [Entry] = [
            .own(.alwaysHiddenDivider, x: 1830, width: 1), .own(.alwaysHiddenExtension, x: 1847, width: 0),
            .own(.hiddenDivider, x: 1900, width: 1), .item("a", x: 1910, width: 24),
            .own(.hiddenExtension, x: 1940, width: 0), .own(.icon, x: 1965, width: 24),
        ]
        #expect(
            !ItemDrag.landed(ItemMove(item: key("a"), after: .control(.alwaysHiddenDivider)), in: reading(splitEntries))
        )
    }

    @Test(
        "SPEC-FURL-2026-11-25-001 R2.a, R2.b: untrimmedControls is empty when target zone has items or targets icon, and names only empty-zone boundary controls",
        .tags(.negative))
    func untrimmedControlsOnlyForEmptyZoneBoundaries() {
        let populated = reading(Self.standard)
        // R2.a: Hidden already has `h1`, Always hidden has `x`, Visible has `a`, `b`.
        #expect(
            ItemDrag.untrimmedControls(
                for: ItemMove(item: key("a"), after: .control(.alwaysHiddenDivider)), in: populated
            ).isEmpty)
        #expect(
            ItemDrag.untrimmedControls(for: ItemMove(item: key("a"), after: .item(key("h1"))), in: populated).isEmpty)
        #expect(
            ItemDrag.untrimmedControls(for: ItemMove(item: key("h1"), after: .control(.icon)), in: populated).isEmpty)
        #expect(ItemDrag.untrimmedControls(for: ItemMove(item: key("a"), after: nil), in: populated).isEmpty)
        // Already landed move needs nothing.
        #expect(
            ItemDrag.untrimmedControls(
                for: ItemMove(item: key("h1"), after: .control(.alwaysHiddenDivider)), in: populated
            ).isEmpty)

        // R2.b: Empty Hidden (`h1` removed) -> needs Always hidden pair + first item of Hidden pair, never `hiddenFiller`.
        var emptyHiddenEntries = Self.standard
        emptyHiddenEntries.remove(at: 3)
        let emptyHidden = reading(emptyHiddenEntries)
        #expect(
            ItemDrag.untrimmedControls(
                for: ItemMove(item: key("a"), after: .control(.alwaysHiddenDivider)), in: emptyHidden)
                == [.alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider])

        // R2.b + F3: Empty Always hidden with misplaced `hiddenFiller` at index 0 -> includes `.hiddenFiller` too.
        let fillerAtZero: [Entry] = [
            .own(.hiddenFiller, x: 1829, width: 1),
            .own(.alwaysHiddenDivider, x: 1830, width: 1), .own(.alwaysHiddenExtension, x: 1831, width: 1),
            .item("h1", x: 1840, width: 24),
            .own(.hiddenDivider, x: 1870, width: 1), .own(.hiddenExtension, x: 1871, width: 1),
            .own(.icon, x: 1880, width: 24),
            .item("a", x: 1920, width: 24),
        ]
        #expect(
            ItemDrag.untrimmedControls(for: ItemMove(item: key("a"), after: nil), in: reading(fillerAtZero))
                == [.alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenFiller])
    }

    /// A reading of `entries`' items in the order `order` names them, laid out again left to right.
    private func reading(order: [ItemIdentity], from entries: [Entry]) -> MenuBarReading {
        let original = reading(entries)
        var x = 1800.0
        let laidOut = order.compactMap { identity -> Entry? in
            guard let index = original.identities.firstIndex(of: identity) else { return nil }
            defer { x += 30 }
            switch entries[index] {
            case .item(let name, _, let width): return .item(name, x: x, width: width)
            case .own(let control, _, let width): return .own(control, x: x, width: width)
            }
        }
        return reading(laidOut)
    }
}
