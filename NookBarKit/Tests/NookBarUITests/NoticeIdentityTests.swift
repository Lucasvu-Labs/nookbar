import NookBarCore
import Testing

@testable import NookBarUI

/// Settings › Menu Bar lists the zones' notices and the arrangement's in one Form section. A grouped Form draws one row
/// per identity across the whole section, so two rows that share an identity draw the same notice, and the other one is
/// lost (SPEC-FURL-2026-11-13-002 R1, D1).
@Suite("Notice identity")
struct NoticeIdentityTests {
    /// Every zone notice, each problem included.
    static let zoneNotices: [ZonesController.Notice] = [
        .uncleanStart, .problem(.outOfOrder), .problem(.missing(.hiddenDivider)), .problem(.lengthsExhausted),
        .problem(.notPlaced), .iconWithoutRoom, .hiddenMayShow,
    ]

    /// Every arrangement notice, with a count, a name or a result where it takes one.
    static let arrangementNotices: [LayoutController.Notice] = [
        .needsAccessibility, .cannotPost, .recordsDrags, .running(.settings, moved: 1, of: 5), .unsettled,
        .result(mouseInUse), .mode(.focusMode), .mode(.cleanSetup), .locked("Work"), .movedBack("Work"),
        .switching(to: "Work", moved: 1, of: 3), .zonesProblem,
    ]

    static let mouseInUse = LastArrangement(kind: .settings, result: .refused(.blocked(.mouseInUse)))

    @Test("R1.a: no zone notice shares its row with an arrangement notice", .tags(.negative))
    func distinctAcrossLists() {
        let zones = Set(Self.zoneNotices.map(\.rowID))
        let arrangement = Set(Self.arrangementNotices.map(\.rowID))
        #expect(zones.isDisjoint(with: arrangement))
    }

    @Test("R1.a: the owner's two screenshots: each notice keeps a row of its own")
    func ownersScreenshots() {
        // 23:16: a zone notice above the hint, the mouse in use below it; 23:13: no room, and an arrangement notice
        // below the hint. The narrower-display notice of 23:16 is retired (R6 of SPEC-FURL-2026-11-20-001).
        #expect(ZonesController.Notice.hiddenMayShow.rowID != LayoutController.Notice.result(Self.mouseInUse).rowID)
        #expect(ZonesController.Notice.iconWithoutRoom.rowID != LayoutController.Notice.unsettled.rowID)
    }

    @Test("R1.a: kinds that can show together in one list have rows of their own")
    func distinctWithinEachList() {
        // At most one problem shows at a time, so the problems share the problem row.
        let zoneKinds =
            Self.zoneNotices.filter { if case .problem = $0 { false } else { true } } + [.problem(.notPlaced)]
        #expect(Set(zoneKinds.map(\.rowID)).count == zoneKinds.count)
        #expect(Set(Self.arrangementNotices.map(\.rowID)).count == Self.arrangementNotices.count)
    }

    @Test("R1.c: a notice keeps its row while its count, name or result changes")
    func stable() {
        let first = LayoutController.Notice.running(.settings, moved: 1, of: 5)
        #expect(first.rowID == LayoutController.Notice.running(.settings, moved: 2, of: 5).rowID)
        let switching = LayoutController.Notice.switching(to: "Work", moved: 0, of: 3)
        #expect(switching.rowID == LayoutController.Notice.switching(to: "Work", moved: 1, of: 3).rowID)
        #expect(LayoutController.Notice.locked("Work").rowID == LayoutController.Notice.locked("Home").rowID)
        let failed = LastArrangement(kind: .restore, result: .failed(.notReached, drags: 2))
        #expect(LayoutController.Notice.result(Self.mouseInUse).rowID == LayoutController.Notice.result(failed).rowID)
        #expect(ZonesController.Notice.problem(.outOfOrder).rowID == ZonesController.Notice.problem(.notPlaced).rowID)
    }

    @Test("ArrangementNotices omits static and transient notices duplicated by ZoneWellsView (SPEC-002 R1.a)")
    func omitsDuplicatedStaticNotices() {
        let filtered = ArrangementNotices.visible(
            in: [
                .recordsDrags, .locked("Work"), .running(.settings, moved: 1, of: 3),
                .switching(to: "Work", moved: 1, of: 2), .unsettled,
            ],
            showsLock: true,
            omitting: ArrangementNotices.inlineDuplicates)
        #expect(filtered == [LayoutController.Notice.unsettled])
    }

    @Test(
        "Settings › Menu Bar leaves out only the notices the wells show, so a locked profile stays named while the wells show another notice (SPEC-FURL-2026-11-18-008 R4)",
        .tags(.negative))
    func omitsOnlyWhatTheWellsShow() {
        let whileRecording = ArrangementNotices.omitted(fullReading: true, wellNotices: [.recordsDrags, nil])
        #expect(whileRecording == [LayoutController.Notice.recordsDrags.rowID])
        #expect(!whileRecording.contains(LayoutController.Notice.locked("Work").rowID))
        // A permission notice the wells show stays up top beside its Allow… row: it is no inline duplicate.
        #expect(ArrangementNotices.omitted(fullReading: true, wellNotices: [.cannotPost, nil]).isEmpty)
        #expect(
            ArrangementNotices.omitted(
                fullReading: true, wellNotices: [.locked("Work"), .running(.settings, moved: 1, of: 3)])
                == [
                    LayoutController.Notice.locked("").rowID,
                    LayoutController.Notice.running(.settings, moved: 0, of: 0).rowID,
                ])
        #expect(ArrangementNotices.omitted(fullReading: false, wellNotices: [.recordsDrags, nil]).isEmpty)
        #expect(ArrangementNotices.omitted(fullReading: true, wellNotices: nil).isEmpty)
    }
}
