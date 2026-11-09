import Foundation
import NookBarCore
import Testing

/// The leases rules hold (R6 of slice 9, RULE-09).
@Suite("Reveal leases")
struct RevealLeasesTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let stats = ItemKey(text: "com.example.stats")!

    @Test("two rules on one zone share a lease that ends at the later end (R6.a)")
    func merge() {
        var leases = RevealLeases()
        #expect(leases.add(.zone(.hidden), zone: .hidden, until: start.addingTimeInterval(10)) == .began)
        #expect(leases.add(.zone(.hidden), zone: .hidden, until: start.addingTimeInterval(35)) == .extended)
        #expect(leases.count == 1)
        #expect(leases.expire(at: start.addingTimeInterval(10)).isEmpty)
        #expect(leases.nextEnd == start.addingTimeInterval(35))
        #expect(leases.expire(at: start.addingTimeInterval(35)) == [.zone(.hidden)])
        #expect(leases.count == 0)
        #expect(leases.nextEnd == nil)
    }

    @Test("a shorter request never shortens a lease", .tags(.negative))
    func neverShorter() {
        var leases = RevealLeases()
        leases.add(.zone(.alwaysHidden), zone: .alwaysHidden, until: start.addingTimeInterval(30))
        leases.add(.zone(.alwaysHidden), zone: .alwaysHidden, until: start.addingTimeInterval(5))
        #expect(leases.nextEnd == start.addingTimeInterval(30))
    }

    @Test("an item's lease moves with its item to another zone")
    func moved() {
        var leases = RevealLeases()
        leases.add(.item(stats), zone: .hidden, until: start.addingTimeInterval(10))
        #expect(
            leases.add(.item(stats), zone: .alwaysHidden, until: start.addingTimeInterval(5)) == .moved(from: .hidden))
        #expect(
            leases.leases[.item(stats)] == RevealLeases.Lease(zone: .alwaysHidden, end: start.addingTimeInterval(10)))
    }

    @Test("a lease whose item is gone from the reading ends; zones' leases stay (R6.d)", .tags(.negative))
    func dropMissing() {
        var leases = RevealLeases()
        leases.add(.item(stats), zone: .hidden, until: start.addingTimeInterval(10))
        leases.add(.zone(.hidden), zone: .hidden, until: start.addingTimeInterval(10))
        #expect(leases.drop(itemsMissingFrom: [stats]).isEmpty)
        #expect(leases.drop(itemsMissingFrom: []) == [.item(stats)])
        #expect(leases.leases.keys.map { $0 } == [.zone(.hidden)])
    }

    @Test("removing every lease returns each target once (quit)")
    func removeAll() {
        var leases = RevealLeases()
        leases.add(.item(stats), zone: .hidden, until: start)
        leases.add(.zone(.hidden), zone: .hidden, until: start)
        #expect(Set(leases.removeAll()) == [.item(stats), .zone(.hidden)])
        #expect(leases.count == 0)
    }
}
