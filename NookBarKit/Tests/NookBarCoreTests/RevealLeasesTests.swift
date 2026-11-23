import Foundation
import NookBarCore
import Testing

/// The leases rules hold (R6 of slice 9, RULE-09).
@Suite("Reveal leases")
struct RevealLeasesTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let stats = unwrapped(ItemKey(text: "com.example.stats"))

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

    @Test("SPEC-003 R2: distantFuture holds skip nextEnd and per-rule holds preserve RULE-09 when one rule ends")
    func perRuleStatefulHolds() {
        let r1 = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        let r2 = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        var leases = RevealLeases()
        #expect(leases.add(.zone(.hidden), zone: .hidden, until: .distantFuture, rule: r1) == .began)
        #expect(leases.nextEnd == nil)
        #expect(leases.add(.zone(.hidden), zone: .hidden, until: start.addingTimeInterval(20), rule: r2) == .extended)
        // While r1 holds distantFuture, nextEnd stays nil (the zone will not expire at +20 s!).
        #expect(leases.nextEnd == nil)

        // Ending r1 while r2's 20 s lease is still in the future keeps the zone open and exposes +20 s as nextEnd!
        #expect(leases.removeRule(r1, at: start.addingTimeInterval(5)).isEmpty)
        #expect(leases.nextEnd == start.addingTimeInterval(20))
        #expect(leases.expire(at: start.addingTimeInterval(20)) == [.zone(.hidden)])
        #expect(leases.count == 0)
    }

    @Test(
        "SPEC-003 R2: removing a rule keeps a target an unnamed hold still covers, and ends it once that hold is past (SPEC-FURL-2026-11-18-008 R5)"
    )
    func removeRuleWithAnonymousHold() {
        let rule = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
        var covered = RevealLeases()
        covered.add(.zone(.hidden), zone: .hidden, until: start.addingTimeInterval(30))
        covered.add(.zone(.hidden), zone: .hidden, until: .distantFuture, rule: rule)
        #expect(covered.removeRule(rule, at: start.addingTimeInterval(5)).isEmpty)
        #expect(covered.nextEnd == start.addingTimeInterval(30))
        #expect(covered.count == 1)

        var past = RevealLeases()
        past.add(.zone(.hidden), zone: .hidden, until: start.addingTimeInterval(3))
        past.add(.zone(.hidden), zone: .hidden, until: .distantFuture, rule: rule)
        #expect(past.removeRule(rule, at: start.addingTimeInterval(5)) == [.zone(.hidden)])
        #expect(past.count == 0)
    }
}
