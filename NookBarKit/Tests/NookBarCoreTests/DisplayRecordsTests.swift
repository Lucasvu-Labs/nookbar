import Foundation
import NookBarCore
import Testing

/// HIDE-09 (R3, R4, R7 of SPEC-FURL-2026-11-10-001): what NookBar remembers of each display, by its UUID.
@Suite("Display records")
struct DisplayRecordsTests {
    private let a = unwrapped(DisplayKey(uuid: "5A1E0000-0000-4000-8000-00000000000A"))
    private let b = unwrapped(DisplayKey(uuid: "5A1E0000-0000-4000-8000-00000000000B"))

    private var hiddenShown: ZoneVisibility {
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        return visibility
    }

    private func key(_ index: Int) -> DisplayKey {
        unwrapped(DisplayKey(uuid: String(format: "00000000-0000-0000-0000-%012d", index)))
    }

    @Test("a display's UUID is kept in upper case, and text that is not a UUID is no key")
    func keys() {
        #expect(
            DisplayKey(uuid: "5a1e0000-0000-4000-8000-00000000000a")?.uuid == "5A1E0000-0000-4000-8000-00000000000A")
        #expect(DisplayKey(uuid: "built-in") == nil)
        #expect(DisplayKey(uuid: "") == nil)
    }

    @Test("a display's record keeps its zones and its choice, and moves to the front when used (R3)")
    func recordsMoveToTheFront() {
        var records = DisplayRecords()
        records.setZones(.collapsed, for: a)
        records.setAutoCollapse(.off, for: b)
        #expect(records.records.map(\.display) == [b, a])
        records.setZones(hiddenShown, for: a)
        #expect(records.records.map(\.display) == [a, b])
        #expect(records.record(for: a) == DisplayRecord(display: a, zones: hiddenShown))
        #expect(records.record(for: b) == DisplayRecord(display: b, zones: nil, autoCollapse: .off))
        #expect(records.record(for: nil) == nil)
    }

    @Test("R3.b: at most 16 records are kept, the least recently used dropped", .tags(.negative))
    func atMostSixteen() {
        var records = DisplayRecords((1...17).map { DisplayRecord(display: key($0)) })
        #expect(records.count == 16)
        #expect(records.records.last?.display == key(16))
        records.setZones(.collapsed, for: key(17))
        #expect(records.count == 16)
        #expect(records.records.first?.display == key(17))
        #expect(records.record(for: key(16)) == nil)
    }

    @Test("a second record of the same display is left out", .tags(.negative))
    func oneRecordPerDisplay() {
        let records = DisplayRecords([
            DisplayRecord(display: a, autoCollapse: .off), DisplayRecord(display: a, autoCollapse: .on),
        ])
        #expect(records.count == 1)
        #expect(records.autoCollapseChoice(for: a) == .off)
    }

    @Test("R4.d: the zones to restore are the display's record's, else the shared zones")
    func zonesToRestore() {
        var records = DisplayRecords()
        records.setZones(.collapsed, for: a)
        #expect(records.zones(for: a, fallback: .allShown) == .collapsed)
        #expect(records.zones(for: b, fallback: .allShown) == .allShown)
        records.setAutoCollapse(.off, for: b)
        #expect(records.zones(for: b, fallback: .allShown) == .allShown)
        #expect(records.zones(for: nil, fallback: hiddenShown) == hiddenShown)
    }

    @Test("R4.a: a display's own choice decides auto-collapse; Same as all displays follows the shared setting")
    func autoCollapseChoice() {
        var records = DisplayRecords()
        records.setAutoCollapse(.off, for: a)
        records.setAutoCollapse(.on, for: b)
        #expect(!records.autoCollapses(for: a, shared: true))
        #expect(records.autoCollapses(for: b, shared: false))
        records.setAutoCollapse(.sameAsAll, for: b)
        #expect(!records.autoCollapses(for: b, shared: false))
        #expect(records.autoCollapses(for: nil, shared: true))
        #expect(records.autoCollapseChoice(for: a) == .off)
        #expect(records.autoCollapseChoice(for: key(9)) == .sameAsAll)
    }

    @Test("R7.b: a display's place among the displays, the main one first; nothing for one that is not there")
    func positions() {
        let displays = [
            DisplayMetrics(frame: .zero, visibleFrame: .zero, key: b),
            DisplayMetrics(frame: .zero, visibleFrame: .zero, key: a),
        ]
        #expect(DisplayPosition.of(a, in: displays) == DisplayPosition(index: 2, count: 2))
        #expect(DisplayPosition.of(a, in: displays)?.text == "display 2 of 2")
        #expect(DisplayPosition.of(key(3), in: displays) == nil)
        #expect(DisplayPosition.of(nil, in: displays) == nil)
    }
}
