import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// What Settings › Menu Bar says under a reading that some apps left incomplete (SPEC-FURL-2026-11-20-004, R3).
@Suite("Incomplete reading notice")
struct IncompleteNoticeTests {
    private static let general = "Some apps did not answer in time, so the list may miss items."

    /// A reading of apps with these names and outcomes, in this order, with no item.
    private func reading(_ apps: [(String, ScanOutcome)]) -> MenuBarReading {
        let scan = MenuBarScan(
            trusted: true,
            apps: apps.enumerated().map { index, app in
                AppScan(
                    target: ScanTarget(processIdentifier: Int32(index + 1), bundleIdentifier: nil, name: app.0),
                    outcome: app.1)
            },
            items: [])
        return MenuBarReading(scan: scan, readAt: ContinuousClock.now, readDate: Date())
    }

    @Test("one app that did not answer in time is named (R3.a)")
    func oneApp() {
        let notice = reading([("Example Notes", .read), ("Example Finder", .timedOut)]).incompleteNotice
        #expect(notice == "Example Finder did not answer in time, so the list may miss items.")
    }

    @Test("two apps that did not answer in time are named, and an app the deadline cut off is not (R3.b)")
    func twoApps() {
        let notice = reading([
            ("Example Notes", .timedOut), ("Example Weather", .notReached), ("Example Tools", .timedOut),
        ]).incompleteNotice
        #expect(notice == "Example Notes and Example Tools did not answer in time, so the list may miss items.")
    }

    @Test("four processes with two names are named once each, in the reading's order (R3.h)")
    func fourProcessesTwoNames() {
        let notice = reading([
            ("Example Web", .timedOut), ("Example Web", .timedOut), ("Example Mail", .timedOut),
            ("Example Web", .timedOut),
        ]).incompleteNotice
        #expect(notice == "Example Web and Example Mail did not answer in time, so the list may miss items.")
    }

    @Test("a name given twice is named once, and an empty name is left out (R3.e)", .tags(.negative))
    func repeatedAndEmptyNames() {
        let notice = reading([("Example Web", .timedOut), ("", .timedOut), ("Example Web", .timedOut)])
            .incompleteNotice
        #expect(notice == "Example Web did not answer in time, so the list may miss items.")
    }

    @Test(
        "four names, only empty names, or only apps the deadline cut off give the general sentence (R3.c, R3.d, R3.i)",
        .tags(.negative))
    func generalSentence() {
        let four = reading(
            ["Example Notes", "Example Tools", "Example Weather", "Example Finder"].map { ($0, ScanOutcome.timedOut) })
        let unnamed = reading([("", .timedOut), ("", .timedOut)])
        let cutOff = reading([("Example Notes", .read), ("Example Tools", .notReached)])
        #expect(four.incompleteNotice == Self.general)
        #expect(unnamed.incompleteNotice == Self.general)
        #expect(cutOff.incompleteNotice == Self.general)
    }

    @Test("the names are joined in the language of the sentence, not in the region's (R3.b, R3.f)")
    func listingFollowsTheLocalization() {
        let names = ["Example Notes", "Example Tools"]
        #expect(MenuBarReading.listing(names, localization: "en") == "Example Notes and Example Tools")
        #expect(MenuBarReading.listing(names, localization: "vi") == "Example Notes và Example Tools")
    }

    @Test("a complete reading has no notice (R3.g)", .tags(.negative))
    func completeReading() {
        #expect(reading([("Example Notes", .read), ("Example Finder", .noExtrasBar)]).incompleteNotice == nil)
    }
}
