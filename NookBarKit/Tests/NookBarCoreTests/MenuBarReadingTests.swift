import Foundation
import NookBarCore
import Testing

/// Readings as NookBarScanner's replies give them, mapped into NookBarCore (R3, R7).
@Suite("Menu bar reading")
struct MenuBarReadingTests {
    private let now = ContinuousClock.now
    private static let agent = "com.apple.MenuBarAgent"

    private static func target(_ bundle: String?, _ pid: Int32) -> ScanTarget {
        ScanTarget(processIdentifier: pid, bundleIdentifier: bundle, name: bundle ?? "unnamed")
    }

    private static func item(
        _ bundle: String?, x: Double, identifier: String? = nil, title: String? = nil, description: String? = nil
    ) -> ScannedItem {
        ScannedItem(
            reading: ItemReading(
                bundleIdentifier: bundle, identifier: identifier, title: title, description: description,
                frame: ScreenRect(x: x, y: 3.5, width: 24, height: 24)),
            appName: bundle ?? "unnamed")
    }

    /// The reading of this Mac on 2026-11-07, listed in the scanner's order, not left to right: seven apps with one
    /// item each, three unnamed MenuBarAgent items and NookBar's icon, with the identifier slice 3 sets on it.
    static let thisMac = MenuBarScan(
        trusted: true,
        apps: [
            AppScan(target: target(agent, 1), outcome: .read),
            AppScan(target: target("pl.maketheweb.cleanshotx", 2), outcome: .read),
            AppScan(target: target("com.codetay.XKey", 3), outcome: .read),
            AppScan(target: target("com.tunabellysoftware.tgpro", 4), outcome: .read),
            AppScan(target: target("com.apphousekitchen.aldente-pro", 5), outcome: .read),
            AppScan(target: target("com.adguard.mac.adguard", 6), outcome: .read),
            AppScan(target: target("com.apple.dt.mcp-server", 7), outcome: .read),
            AppScan(target: target("vn.io.lucasvu.switchboard", 8), outcome: .read),
            AppScan(target: target("com.lucasvu-labs.nookbar", 9), outcome: .read),
            AppScan(target: target("com.apple.finder", 10), outcome: .noExtrasBar),
            AppScan(target: target("com.apple.dock", 11), outcome: .noExtrasBar),
        ],
        items: [
            item(agent, x: 2149), item(agent, x: 2395), item(agent, x: 2437),
            item("pl.maketheweb.cleanshotx", x: 2106), item("com.codetay.XKey", x: 2070),
            item("com.tunabellysoftware.tgpro", x: 2221), item("com.apphousekitchen.aldente-pro", x: 2317),
            item("com.adguard.mac.adguard", x: 2181),
            item("com.apple.dt.mcp-server", x: 2351, description: "Xcode MCP"),
            item("vn.io.lucasvu.switchboard", x: 2036, title: "SB"),
            item(
                "com.lucasvu-labs.nookbar", x: 2006, identifier: "com.lucasvu-labs.nookbar.icon", description: "NookBar"
            ),
        ],
        duration: .milliseconds(40))

    private func reading(_ scan: MenuBarScan) -> MenuBarReading {
        MenuBarReading(scan: scan, readAt: now, readDate: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test("this Mac's reading: 7 named, 3 system items and NookBar's icon, left to right by their frames")
    func thisMacReading() throws {
        let reading = reading(Self.thisMac)
        #expect(reading.counts == ItemCounts(stable: 7, system: 3, temporary: 0, own: 1))
        #expect(
            reading.items.map(\.reading.frame.x) == [2006, 2036, 2070, 2106, 2149, 2181, 2221, 2317, 2351, 2395, 2437])
        try #require(reading.identities.count == 11)
        #expect(reading.identities.first == .own("com.lucasvu-labs.nookbar.icon"))
        #expect(reading.identities[1].stableKey?.text == "vn.io.lucasvu.switchboard")
        #expect(reading.identities[4] == .system(position: 4))
        #expect(reading.ownItemsFound)
        #expect(reading.isComplete)
        #expect(reading.apps(.read) == 9)
        #expect(reading.apps(.noExtrasBar) == 2)
    }

    @Test("NookBar's own item without its identifier is not NookBar's, so the decision holds", .tags(.negative))
    func ownItemWithoutIdentifier() {
        var scan = Self.thisMac
        scan.items[10] = Self.item("com.lucasvu-labs.nookbar", x: 2006, description: "NookBar")
        let reading = reading(scan)
        #expect(!reading.ownItemsFound)
        #expect(reading.identities.first?.stableKey?.text == "com.lucasvu-labs.nookbar")
        #expect(
            reading.decision(itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: true)
                == .hold([.ownItemsMissing]))
    }

    @Test("an app that timed out leaves the reading incomplete, so the decision holds", .tags(.negative))
    func timedOutApp() {
        var scan = Self.thisMac
        scan.apps[1].outcome = .timedOut
        let reading = reading(scan)
        #expect(!reading.isComplete)
        #expect(
            reading.decision(itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: true)
                == .hold([.incompleteReading]))
    }

    @Test("not trusted, not reached, failed and dropped elements leave a reading incomplete; refused does not")
    func completeness() {
        for outcome in [ScanOutcome.timedOut, .notReached, .failed, .notTrusted] {
            var scan = Self.thisMac
            scan.apps[9].outcome = outcome
            #expect(!reading(scan).isComplete, "\(outcome)")
        }
        for outcome in [ScanOutcome.read, .noExtrasBar, .refused] {
            var scan = Self.thisMac
            scan.apps[9].outcome = outcome
            #expect(reading(scan).isComplete, "\(outcome)")
        }
        var untrusted = Self.thisMac
        untrusted.trusted = false
        #expect(!reading(untrusted).isComplete)
        var dropped = Self.thisMac
        dropped.droppedElements = 3
        #expect(!reading(dropped).isComplete)
    }

    @Test("a complete reading of named items whose set has not changed for 25 s may be saved")
    func records() {
        let reading = reading(Self.thisMac)
        #expect(
            reading.decision(itemSetChangedAt: now.advanced(by: .seconds(-25)), mainMenuBarOnScreen: true) == .record)
        #expect(
            reading.decision(itemSetChangedAt: now.advanced(by: .seconds(-24)), mainMenuBarOnScreen: true)
                == .hold([.unsettled]))
    }

    @Test("with the main display's menu bar off screen, the decision holds", .tags(.negative))
    func menuBarHidden() {
        #expect(
            reading(Self.thisMac).decision(
                itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: false)
                == .hold([.menuBarHidden]))
    }

    @Test("the summary gives counts and case names, 7 of 7 named on this Mac")
    func summary() {
        #expect(
            reading(Self.thisMac).summary
                == "11 items from 9 of 11 apps in 40 ms, complete; 7 of 7 named, 3 system, 0 by position, 1 NookBar's; outcomes: read 9, no-extras-bar 2; scanner trusted"
        )
    }

    @Test("a scan's log line gives its trigger, the counts, the menu bar and the decision")
    func logLine() {
        #expect(
            reading(Self.thisMac).logLine(trigger: .launch, mainMenuBarOnScreen: true, decision: .hold([.unsettled]))
                == "Scan launch: 11 items from 9 of 11 apps in 40 ms, complete; 7 of 7 named, 3 system, 0 by position, 1 NookBar's; outcomes: read 9, no-extras-bar 2; scanner trusted; main menu bar on screen; layout hold: unsettled"
        )
        #expect(
            reading(Self.thisMac).logLine(trigger: .settle, mainMenuBarOnScreen: false, decision: .record).hasSuffix(
                "; main menu bar hidden; layout record"))
    }

    @Test("the summary names no item, title or bundle", .tags(.negative))
    func summaryHoldsNoName() {
        let scan = MenuBarScan(
            trusted: false,
            apps: [
                AppScan(target: Self.target("com.tinyspeck.slackmacgap", 1), outcome: .read),
                AppScan(target: Self.target("com.example.hung", 2), outcome: .timedOut),
            ],
            items: [Self.item("com.tinyspeck.slackmacgap", x: 10, title: "Slack")],
            droppedElements: 2, duration: .milliseconds(612))
        let summary = reading(scan).summary
        #expect(
            summary
                == "1 item from 1 of 2 apps in 612 ms, partial; 1 of 1 named, 0 system, 0 by position, 0 NookBar's; outcomes: read 1, timed-out 1; 2 elements dropped; scanner not trusted"
        )
        #expect(!summary.contains("Slack"))
        #expect(!summary.contains("tinyspeck"))
        #expect(!summary.contains("example"))
    }
}
