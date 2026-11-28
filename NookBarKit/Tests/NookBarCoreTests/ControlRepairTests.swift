import Foundation
import NookBarCore
import Testing

@Suite("Control repair")
struct ControlRepairTests {
    private func key(_ name: String) -> ItemKey {
        unwrapped(ItemKey(text: "com.example." + name))
    }

    private func reading(
        order: [ControlOrItem],
        ownSpans: inout [ControlItem: ClosedRange<Double>]
    ) -> MenuBarReading {
        var x = 1800.0
        var scanned: [ScannedItem] = []
        var apps: [ScanTarget] = [
            ScanTarget(processIdentifier: 1, bundleIdentifier: "com.lucasvu-labs.nookbar", name: "NookBar")
        ]
        var nextPID: Int32 = 2
        for entry in order {
            switch entry {
            case .own(let control, let axWidth, let appKitWidth):
                let span = x...(x + appKitWidth)
                ownSpans[control] = span
                scanned.append(
                    ScannedItem(
                        reading: ItemReading(
                            bundleIdentifier: "com.lucasvu-labs.nookbar",
                            identifier: control.identifier,
                            frame: ScreenRect(x: x + 2, y: 3, width: axWidth, height: 24)),
                        appName: "NookBar"))
                x += appKitWidth
            case .item(let name, let width):
                apps.append(
                    ScanTarget(
                        processIdentifier: nextPID,
                        bundleIdentifier: "com.example." + name,
                        name: name))
                nextPID += 1
                scanned.append(
                    ScannedItem(
                        reading: ItemReading(
                            bundleIdentifier: "com.example." + name,
                            frame: ScreenRect(x: x, y: 3, width: width, height: 24)),
                        appName: name))
                x += width
            }
        }
        let scan = MenuBarScan(
            trusted: true,
            apps: apps.map { AppScan(target: $0, outcome: .read) },
            items: scanned,
            duration: .milliseconds(20))
        return MenuBarReading(scan: scan, readAt: .now, readDate: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private enum ControlOrItem {
        case own(ControlItem, axWidth: Double = 2, appKitWidth: Double = 17)
        case item(String, width: Double = 24)
    }

    @Test("R3.a: separated hidden pair and stray item before icon repair cleanly to touching canonical order")
    func repairsSeparatedHiddenPairAndStrayItemBeforeIcon() throws {
        var bar: [ControlOrItem] = [
            .own(.alwaysHiddenDivider, axWidth: 3, appKitWidth: 17),
            .own(.alwaysHiddenExtension, axWidth: 2, appKitWidth: 16),
            .item("hidden0"),
            .own(.hiddenDivider, axWidth: 11, appKitWidth: 25),
            .item("redcup"),
            .item("shield"),
            .own(.hiddenExtension, axWidth: 2, appKitWidth: 16),
            .item("pen"),
            .own(.icon, axWidth: 24, appKitWidth: 38),
            .item("clock"),
        ]

        // Step 1: move hiddenExtension left of icon using AppKit ownSpans (even though AX width is 2 pt).
        var spans1: [ControlItem: ClosedRange<Double>] = [:]
        let r1 = reading(order: bar, ownSpans: &spans1)
        let move1 = try #require(ControlRepair.nextMove(in: r1, ownSpans: spans1))
        #expect(move1.control == .hiddenExtension)
        #expect(move1.anchor == .icon)
        #expect(move1.beforeAnchor)
        let extSpan = try #require(spans1[.hiddenExtension])
        let iconSpan = try #require(spans1[.icon])
        #expect(abs(move1.points.start.x - (extSpan.lowerBound + extSpan.upperBound) / 2) < 0.01)
        #expect(
            abs(
                move1.points.end.x
                    - (iconSpan.lowerBound + ItemDrag.nearShare * (iconSpan.upperBound - iconSpan.lowerBound)))
                < 0.01)
        #expect(!ControlRepair.landed(move1, in: r1))

        // Apply step 1: hiddenExtension lands just left of icon.
        let ext = bar.remove(at: 6)
        bar.insert(ext, at: 7)  // before icon (index 8 before removal -> index 7)
        var spans2: [ControlItem: ClosedRange<Double>] = [:]
        let r2 = reading(order: bar, ownSpans: &spans2)
        #expect(ControlRepair.landed(move1, in: r2))

        // Step 2: move hiddenDivider left of hiddenExtension.
        let move2 = try #require(ControlRepair.nextMove(in: r2, ownSpans: spans2))
        #expect(move2.control == .hiddenDivider)
        #expect(move2.anchor == .hiddenExtension)
        #expect(move2.beforeAnchor)

        let div = bar.remove(at: 3)
        bar.insert(div, at: 6)  // just left of hiddenExtension
        var spans3: [ControlItem: ClosedRange<Double>] = [:]
        let r3 = reading(order: bar, ownSpans: &spans3)
        #expect(ControlRepair.landed(move2, in: r3))
        #expect(ControlRepair.nextMove(in: r3, ownSpans: spans3) == nil)
    }

    @Test("R3.a: swapped or split always-hidden pair repairs cleanly")
    func repairsAlwaysHiddenAndSwappedControls() throws {
        var bar: [ControlOrItem] = [
            .own(.alwaysHiddenDivider),
            .item("stray"),
            .own(.hiddenDivider),
            .own(.hiddenExtension),
            .own(.icon),
            .own(.alwaysHiddenExtension),
        ]
        for _ in 0..<8 {
            var spans: [ControlItem: ClosedRange<Double>] = [:]
            let r = reading(order: bar, ownSpans: &spans)
            guard let move = ControlRepair.nextMove(in: r, ownSpans: spans) else { break }
            let from = bar.firstIndex {
                if case .own(let c, _, _) = $0 { c == move.control } else { false }
            }!
            let moved = bar.remove(at: from)
            let anchor = bar.firstIndex {
                if case .own(let c, _, _) = $0 { c == move.anchor } else { false }
            }!
            bar.insert(moved, at: move.beforeAnchor ? anchor : anchor + 1)
        }
        var finalSpans: [ControlItem: ClosedRange<Double>] = [:]
        let finalReading = reading(order: bar, ownSpans: &finalSpans)
        #expect(ControlRepair.nextMove(in: finalReading, ownSpans: finalSpans) == nil)
        let ownNames = finalReading.identities.compactMap { ControlItem($0) }
        #expect(
            ownNames == [
                .alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenExtension, .icon,
            ])
        // stray item remains in Hidden (between alwaysHiddenExtension and hiddenDivider), not swallowed into Always Hidden.
        let arr = try ArrangementPlanner.read(finalReading.identities, zonesShown: true).get()
        #expect(arr.hidden == [key("stray")])
    }

    @Test(
        "R3.a: an item inside the always-hidden pair is fixed by dropping the extension at the divider's far share (SPEC-FURL-2026-11-18-008 R5)"
    )
    func alwaysHiddenPairDropsAtFarShare() throws {
        var spans: [ControlItem: ClosedRange<Double>] = [:]
        let split = reading(
            order: [
                .own(.alwaysHiddenDivider), .item("stray"), .own(.alwaysHiddenExtension),
                .own(.hiddenDivider), .own(.hiddenExtension), .own(.icon),
            ],
            ownSpans: &spans)
        let move = try #require(ControlRepair.nextMove(in: split, ownSpans: spans))
        #expect(move.control == .alwaysHiddenExtension)
        #expect(move.anchor == .alwaysHiddenDivider)
        #expect(!move.beforeAnchor)
        let divider = try #require(spans[.alwaysHiddenDivider])
        #expect(
            move.points.end.x == divider.lowerBound + ItemDrag.farShare * (divider.upperBound - divider.lowerBound))
    }

    @Test("R3.b: missing control or already-canonical order returns nil", .tags(.negative))
    func returnsNilWhenMissingOrAlreadyOrdered() {
        var partialSpans: [ControlItem: ClosedRange<Double>] = [:]
        let missingIcon = reading(
            order: [
                .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
                .own(.hiddenDivider), .own(.hiddenExtension),
            ],
            ownSpans: &partialSpans)
        #expect(ControlRepair.nextMove(in: missingIcon, ownSpans: partialSpans) == nil)

        var healthySpans: [ControlItem: ClosedRange<Double>] = [:]
        let healthy = reading(
            order: [
                .item("ah"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
                .item("h"), .own(.hiddenDivider), .own(.hiddenExtension), .own(.icon), .item("v"),
            ],
            ownSpans: &healthySpans)
        #expect(ControlRepair.nextMove(in: healthy, ownSpans: healthySpans) == nil)
        #expect(ControlRepair.itemsBetweenHiddenExtensionAndIcon(in: healthy) == [])
        #expect(ControlRepair.itemsBetweenHiddenExtensionAndIcon(in: missingIcon) == nil)

        var detachedSpans: [ControlItem: ClosedRange<Double>] = [:]
        let detached = reading(
            order: [
                .own(.hiddenFiller), .own(.hiddenExtension), .item("antigravity"), .own(.icon), .item("v"),
            ],
            ownSpans: &detachedSpans)
        #expect(
            ControlRepair.itemsBetweenHiddenExtensionAndIcon(in: detached)?.compactMap(\.arrangementKey)
                == [key("antigravity")])

        // The icon listed before the extension is the out-of-order repair's business: nothing to judge here.
        var swappedSpans: [ControlItem: ClosedRange<Double>] = [:]
        let swapped = reading(
            order: [.own(.hiddenFiller), .own(.icon), .item("antigravity"), .own(.hiddenExtension), .item("v")],
            ownSpans: &swappedSpans)
        #expect(ControlRepair.itemsBetweenHiddenExtensionAndIcon(in: swapped) == nil)
    }

    @Test(
        "R1.a: multiple items stranded between hiddenExtension and icon (with and without filler) plan full canonical tuck into Hidden"
    )
    func repairsMultipleStrayItemsBetweenHiddenExtensionAndIcon() throws {
        // With hiddenFiller + 2 stray items (`antigravity`, `slack`) left of icon:
        var barWithFiller: [ControlOrItem] = [
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h0"),
            .own(.hiddenDivider), .own(.hiddenFiller), .own(.hiddenExtension),
            .item("antigravity"), .item("slack"), .own(.icon), .item("clock"),
        ]
        for _ in 0..<8 {
            var spans: [ControlItem: ClosedRange<Double>] = [:]
            let r = reading(order: barWithFiller, ownSpans: &spans)
            guard let move = ControlRepair.nextMove(in: r, ownSpans: spans) else { break }
            let from = barWithFiller.firstIndex {
                if case .own(let c, _, _) = $0 { c == move.control } else { false }
            }!
            let moved = barWithFiller.remove(at: from)
            let anchor = barWithFiller.firstIndex {
                if case .own(let c, _, _) = $0 { c == move.anchor } else { false }
            }!
            barWithFiller.insert(moved, at: move.beforeAnchor ? anchor : anchor + 1)
        }
        var finalFillerSpans: [ControlItem: ClosedRange<Double>] = [:]
        let finalWithFiller = reading(order: barWithFiller, ownSpans: &finalFillerSpans)
        #expect(ControlRepair.itemsBetweenHiddenExtensionAndIcon(in: finalWithFiller) == [])
        #expect(!ControlRepair.fillerMisplaced(in: finalWithFiller))
        #expect(ControlRepair.nextMove(in: finalWithFiller, ownSpans: finalFillerSpans) == nil)
        let arrWithFiller = try ArrangementPlanner.read(finalWithFiller.identities, zonesShown: true).get()
        #expect(arrWithFiller.hidden == [key("h0"), key("antigravity"), key("slack")])
        #expect(arrWithFiller.visible == [key("clock")])

        // Without hiddenFiller + stray item left of icon:
        var barNoFiller: [ControlOrItem] = [
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension),
            .own(.hiddenDivider), .own(.hiddenExtension),
            .item("antigravity"), .own(.icon), .item("clock"),
        ]
        for _ in 0..<8 {
            var spans: [ControlItem: ClosedRange<Double>] = [:]
            let r = reading(order: barNoFiller, ownSpans: &spans)
            guard let move = ControlRepair.nextMove(in: r, ownSpans: spans) else { break }
            let from = barNoFiller.firstIndex {
                if case .own(let c, _, _) = $0 { c == move.control } else { false }
            }!
            let moved = barNoFiller.remove(at: from)
            let anchor = barNoFiller.firstIndex {
                if case .own(let c, _, _) = $0 { c == move.anchor } else { false }
            }!
            barNoFiller.insert(moved, at: move.beforeAnchor ? anchor : anchor + 1)
        }
        var finalNoFillerSpans: [ControlItem: ClosedRange<Double>] = [:]
        let finalNoFiller = reading(order: barNoFiller, ownSpans: &finalNoFillerSpans)
        #expect(ControlRepair.itemsBetweenHiddenExtensionAndIcon(in: finalNoFiller) == [])
        let arrNoFiller = try ArrangementPlanner.read(finalNoFiller.identities, zonesShown: true).get()
        #expect(arrNoFiller.hidden == [key("antigravity")])
        #expect(arrNoFiller.visible == [key("clock")])
    }
}
