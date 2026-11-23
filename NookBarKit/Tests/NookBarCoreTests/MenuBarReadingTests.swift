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

    /// An app with the name macOS shows for it.
    private static func named(_ bundle: String?, _ name: String, _ pid: Int32) -> ScanTarget {
        ScanTarget(processIdentifier: pid, bundleIdentifier: bundle, name: name)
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
    /// item each, three unnamed MenuBarAgent items and NookBar's icon, with the identifier slice 3 sets on it, and the
    /// two dividers slice 4 adds left of it, with every zone shown.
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
            item("com.lucasvu-labs.nookbar", x: 1970, identifier: "com.lucasvu-labs.nookbar.always-hidden-divider"),
            item("com.lucasvu-labs.nookbar", x: 1988, identifier: "com.lucasvu-labs.nookbar.hidden-divider"),
        ],
        duration: .milliseconds(40))

    private func reading(_ scan: MenuBarScan, zonesShown: Bool = true) -> MenuBarReading {
        MenuBarReading(
            scan: scan, readAt: now, readDate: Date(timeIntervalSince1970: 1_800_000_000), zonesShown: zonesShown)
    }

    @Test("this Mac's reading: 7 named, 3 system items and NookBar's three items, left to right by their frames")
    func thisMacReading() throws {
        let reading = reading(Self.thisMac)
        #expect(reading.counts == ItemCounts(stable: 7, system: 3, temporary: 0, own: 3))
        #expect(
            reading.items.map(\.reading.frame.x) == [
                1970, 1988, 2006, 2036, 2070, 2106, 2149, 2181, 2221, 2317, 2351, 2395, 2437,
            ])
        try #require(reading.identities.count == 13)
        #expect(reading.identities.first == .own("com.lucasvu-labs.nookbar.always-hidden-divider"))
        #expect(reading.identities[2] == .own("com.lucasvu-labs.nookbar.icon"))
        #expect(reading.identities[3].stableKey?.text == "vn.io.lucasvu.switchboard")
        #expect(reading.identities[6] == .system(position: 6))
        #expect(reading.ownItemsFound)
        #expect(!reading.zonesCollapsed)
        #expect(reading.zoneCounts == ZoneCounts(alwaysHidden: 0, hidden: 0, visible: 10))
        #expect(reading.isComplete)
        #expect(reading.apps(.read) == 9)
        #expect(reading.apps(.noExtrasBar) == 2)
    }

    @Test("NookBar's own item without its identifier is not NookBar's, so the decision holds", .tags(.negative))
    func ownItemWithoutIdentifier() throws {
        var scan = Self.thisMac
        scan.items[10] = Self.item("com.lucasvu-labs.nookbar", x: 2006, description: "NookBar")
        let reading = reading(scan)
        #expect(!reading.ownItemsFound)
        try #require(reading.identities.count == 13)
        #expect(reading.identities[2].stableKey?.text == "com.lucasvu-labs.nookbar")
        #expect(
            reading.decision(itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: true)
                == .hold([.ownItemsMissing]))
    }

    @Test("a reading without NookBar's dividers has not found NookBar's items, so the decision holds", .tags(.negative))
    func dividersMissing() {
        var scan = Self.thisMac
        scan.items.removeLast(2)
        let reading = reading(scan)
        #expect(!reading.ownItemsFound)
        #expect(reading.zoneCounts == nil)
        #expect(
            reading.decision(itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: true)
                == .hold([.ownItemsMissing]))
    }

    @Test("items count in the zone their place between NookBar's dividers gives, system and unnamed items included")
    func zoneCounts() {
        let nookBar = "com.lucasvu-labs.nookbar"
        let scan = MenuBarScan(
            trusted: true,
            apps: [AppScan(target: Self.target(nookBar, 1), outcome: .read)],
            items: [
                Self.item("com.example.x", x: 100),
                Self.item(nookBar, x: 200, identifier: "\(nookBar).always-hidden-divider"),
                Self.item("com.example.y", x: 300), Self.item("com.example.y", x: 320),
                Self.item(nookBar, x: 400, identifier: "\(nookBar).hidden-divider"),
                Self.item(nookBar, x: 500, identifier: "\(nookBar).icon"), Self.item("com.example.z", x: 600),
                Self.item(Self.agent, x: 700),
            ])
        let reading = reading(scan)
        #expect(reading.zoneCounts == ZoneCounts(alwaysHidden: 1, hidden: 2, visible: 2))
        #expect(reading.summary.contains("; zones: 1 always hidden, 2 hidden, 2 visible;"))
    }

    @Test("the extensions, always on, are NookBar's items and leave the zones counted while every zone shows")
    func extensionsListed() {
        var scan = Self.thisMac
        scan.items.append(
            Self.item("com.lucasvu-labs.nookbar", x: 1996, identifier: "com.lucasvu-labs.nookbar.hidden-extension"))
        scan.items.append(
            Self.item(
                "com.lucasvu-labs.nookbar", x: 1979, identifier: "com.lucasvu-labs.nookbar.always-hidden-extension"))
        let reading = reading(scan)
        #expect(!reading.zonesCollapsed)
        #expect(reading.counts.own == 5)
        #expect(reading.zoneCounts == ZoneCounts(alwaysHidden: 0, hidden: 0, visible: 10))
        #expect(
            reading.decision(itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: true)
                == .record)
    }

    @Test("a reading taken while a zone was collapsed or changing holds and counts no zone", .tags(.negative))
    func collapsedReading() {
        let reading = reading(Self.thisMac, zonesShown: false)
        #expect(reading.zonesCollapsed)
        #expect(reading.zoneCounts == nil)
        #expect(
            reading.decision(itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: true)
                == .hold([.zonesCollapsed]))
        #expect(reading.summary.contains("; zones: unknown;"))
    }

    @Test("a layout marked unsettled after an unclean session pauses recording", .tags(.negative))
    func recordingPaused() {
        #expect(
            reading(Self.thisMac).decision(
                itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: true, recordingPaused: true)
                == .hold([.recordingPaused]))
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

    @Test("the apps that timed out, by name, once each, in the reading's order, empty names left out (R3)")
    func timedOutAppNames() {
        let scan = MenuBarScan(
            trusted: true,
            apps: [
                AppScan(target: Self.named("com.example.web", "Example Web", 1), outcome: .timedOut),
                AppScan(target: Self.named(nil, "", 2), outcome: .timedOut),
                AppScan(target: Self.named("com.example.mail", "Example Mail", 3), outcome: .timedOut),
                AppScan(target: Self.named("com.example.web", "Example Web", 4), outcome: .timedOut),
                AppScan(target: Self.named("com.example.notes", "Example Notes", 5), outcome: .notReached),
                AppScan(target: Self.named("com.example.tools", "Example Tools", 6), outcome: .read),
            ],
            items: [])
        #expect(reading(scan).timedOutAppNames == ["Example Web", "Example Mail"])
        #expect(reading(Self.thisMac).timedOutAppNames.isEmpty)
    }

    @Test("an app that timed out is named neither in the summary nor in the scan's line (INV1)", .tags(.negative))
    func timedOutAppNamedNowhere() {
        var scan = Self.thisMac
        scan.apps[1] = AppScan(
            target: Self.named("pl.maketheweb.cleanshotx", "Example Hung App", 2), outcome: .timedOut)
        let reading = reading(scan)
        let line = reading.logLine(trigger: .launch, mainMenuBarOnScreen: true, decision: .hold([.incompleteReading]))
        #expect(reading.timedOutAppNames == ["Example Hung App"])
        for text in [reading.summary, line] {
            #expect(!text.contains("Example Hung App"))
            #expect(!text.contains("cleanshotx"))
        }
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

    @Test("while NookBar arranges, the decision holds with arranging (R4.d)", .tags(.negative))
    func arranging() {
        #expect(
            reading(Self.thisMac).decision(
                itemSetChangedAt: now.advanced(by: .seconds(-60)), mainMenuBarOnScreen: true, isArranging: true)
                == .hold([.arranging]))
    }

    @Test("a full reading: every zone shown, complete, named, NookBar's items in order, the menu bar on screen")
    func fullReading() {
        #expect(reading(Self.thisMac).isFull(mainMenuBarOnScreen: true))
    }

    @Test(
        "a collapsed zone, an incomplete reading, an unnamed item, a missing or misplaced divider or a hidden bar is not full",
        .tags(.negative))
    func notFull() {
        #expect(!reading(Self.thisMac).isFull(mainMenuBarOnScreen: false))
        #expect(!reading(Self.thisMac, zonesShown: false).isFull(mainMenuBarOnScreen: true))
        var timedOut = Self.thisMac
        timedOut.apps[1].outcome = .timedOut
        #expect(!reading(timedOut).isFull(mainMenuBarOnScreen: true))
        var unnamed = Self.thisMac
        unnamed.items.append(Self.item("com.codetay.XKey", x: 2090))
        #expect(!reading(unnamed).isFull(mainMenuBarOnScreen: true))
        var missing = Self.thisMac
        missing.items.removeLast()
        #expect(!reading(missing).isFull(mainMenuBarOnScreen: true))
        var misplaced = Self.thisMac
        misplaced.items[11] = Self.item(
            "com.lucasvu-labs.nookbar", x: 1995, identifier: "com.lucasvu-labs.nookbar.always-hidden-divider")
        #expect(!reading(misplaced).isFull(mainMenuBarOnScreen: true))
        var iconMissing = Self.thisMac
        iconMissing.items.remove(at: 10)
        #expect(!reading(iconMissing).isFull(mainMenuBarOnScreen: true))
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
                == "13 items from 9 of 11 apps in 40 ms, complete; 7 of 7 named, 3 system, 0 by position, 3 NookBar's; zones: 0 always hidden, 0 hidden, 10 visible; outcomes: read 9, no-extras-bar 2; scanner trusted"
        )
    }

    @Test("a scan's log line gives its trigger, the counts, the menu bar and the decision")
    func logLine() {
        #expect(
            reading(Self.thisMac).logLine(trigger: .launch, mainMenuBarOnScreen: true, decision: .hold([.unsettled]))
                == "Scan launch: 13 items from 9 of 11 apps in 40 ms, complete; 7 of 7 named, 3 system, 0 by position, 3 NookBar's; zones: 0 always hidden, 0 hidden, 10 visible; outcomes: read 9, no-extras-bar 2; scanner trusted; main menu bar on screen; layout hold: unsettled"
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
                == "1 item from 1 of 2 apps in 612 ms, partial; 1 of 1 named, 0 system, 0 by position, 0 NookBar's; zones: unknown; outcomes: read 1, timed-out 1; 2 elements dropped; scanner not trusted"
        )
        #expect(!summary.contains("Slack"))
        #expect(!summary.contains("tinyspeck"))
        #expect(!summary.contains("example"))
    }

    @Test(
        "hasAlwaysHiddenOccupants counts user spacers left of always-hidden-divider and returns nil when collapsed (SPEC-5 R1.a, R1.b)"
    )
    func alwaysHiddenOccupants() {
        let nookBar = "com.lucasvu-labs.nookbar"
        let spacerScan = MenuBarScan(
            trusted: true,
            apps: [AppScan(target: Self.target(nookBar, 1), outcome: .read)],
            items: [
                Self.item(nookBar, x: 100, identifier: ItemIdentity.ownIdentifierPrefix + "spacer.1"),
                Self.item(nookBar, x: 200, identifier: "\(nookBar).always-hidden-divider"),
                Self.item(nookBar, x: 220, identifier: "\(nookBar).always-hidden-extension"),
                Self.item(nookBar, x: 400, identifier: "\(nookBar).hidden-divider"),
                Self.item(nookBar, x: 420, identifier: "\(nookBar).hidden-extension"),
                Self.item(nookBar, x: 500, identifier: "\(nookBar).icon"),
            ])
        let withSpacer = reading(spacerScan)
        #expect(withSpacer.zoneCounts == ZoneCounts(alwaysHidden: 0, hidden: 0, visible: 0))
        #expect(withSpacer.hasAlwaysHiddenOccupants == true)

        var emptyScan = spacerScan
        emptyScan.items.removeFirst()
        #expect(reading(emptyScan).hasAlwaysHiddenOccupants == false)

        let collapsed = reading(spacerScan, zonesShown: false)
        #expect(collapsed.hasAlwaysHiddenOccupants == nil)
    }

    // MARK: - R3 of SPEC-FURL-2026-11-21-001: Always hidden holds only what the owner keeps there

    private static let switchboard = "vn.io.lucasvu.switchboard"

    /// NookBar's five items with every zone shown, `left` left of the always-hidden divider and `right` in Visible.
    private static func occupantScan(left: [ScannedItem], right: [ScannedItem] = []) -> MenuBarScan {
        let nookBar = "com.lucasvu-labs.nookbar"
        return MenuBarScan(
            trusted: true,
            apps: [AppScan(target: target(nookBar, 1), outcome: .read)],
            items: left + [
                item(nookBar, x: 200, identifier: "\(nookBar).always-hidden-divider"),
                item(nookBar, x: 220, identifier: "\(nookBar).always-hidden-extension"),
                item(nookBar, x: 400, identifier: "\(nookBar).hidden-divider"),
                item(nookBar, x: 420, identifier: "\(nookBar).hidden-extension"),
                item(nookBar, x: 500, identifier: "\(nookBar).icon"),
            ] + right)
    }

    private static func key(_ bundle: String, _ name: String? = nil) -> ItemKey {
        unwrapped(ItemKey(bundleIdentifier: bundle, name: name))
    }

    @Test("R3.a: a named item the saved layout does not know does not keep Always hidden holding items")
    func newItemLeftOfTheDivider() {
        let pill = reading(Self.occupantScan(left: [Self.item(Self.switchboard, x: 100, title: "Giữ sáng")]))
        let saved = Arrangement(visible: [Self.key("com.example.stats")], hidden: [Self.key("io.netbird.client")])
        #expect(pill.hasAlwaysHiddenOccupants(saved: saved) == false)
        #expect(pill.hasAlwaysHiddenOccupants(saved: Arrangement()) == false)
    }

    @Test(
        "R3.b, R3.d: a named item counts when the saved layout keeps it in Always hidden, or when there is no saved layout",
        .tags(.negative))
    func keptOrUnsaved() {
        let pill = reading(Self.occupantScan(left: [Self.item(Self.switchboard, x: 100, title: "Giữ sáng")]))
        #expect(pill.hasAlwaysHiddenOccupants(saved: Arrangement(alwaysHidden: [Self.key(Self.switchboard)])) == true)
        #expect(pill.hasAlwaysHiddenOccupants(saved: nil) == true)
        let moved = Arrangement(visible: [Self.key(Self.switchboard)])
        #expect(pill.hasAlwaysHiddenOccupants(saved: moved) == false)
    }

    @Test(
        "R3.c, R3.e: an unnamed, system or locked item, or the owner's own spacer, keeps Always hidden holding items",
        .tags(.negative))
    func itemsThatAlwaysCount() {
        let saved = Arrangement(visible: [Self.key("com.example.stats")])
        let unnamed = reading(Self.occupantScan(left: [Self.item(nil, x: 100)]))
        #expect(unnamed.hasAlwaysHiddenOccupants(saved: saved) == true)
        let system = reading(Self.occupantScan(left: [Self.item(Self.agent, x: 100)]))
        #expect(system.hasAlwaysHiddenOccupants(saved: saved) == true)
        let clock = reading(
            Self.occupantScan(left: [
                Self.item("com.apple.controlcenter", x: 100, identifier: "com.apple.menuextra.clock"),
                Self.item("com.apple.controlcenter", x: 120, identifier: "com.apple.menuextra.battery"),
            ]))
        #expect(clock.hasAlwaysHiddenOccupants(saved: saved) == true)
        let spacer = reading(
            Self.occupantScan(left: [
                Self.item("com.lucasvu-labs.nookbar", x: 100, identifier: ItemIdentity.ownIdentifierPrefix + "spacer.1")
            ]))
        #expect(spacer.hasAlwaysHiddenOccupants(saved: saved) == true)
        let empty = reading(Self.occupantScan(left: []))
        #expect(empty.hasAlwaysHiddenOccupants(saved: saved) == false)
    }

    @Test(
        "R3.f: an item whose own key the saved layout keeps in Hidden does not count, though its app's other key is in Always hidden"
    )
    func otherFormOnlyWhenTheOwnKeyIsUnknown() {
        let pill = Self.item(Self.switchboard, x: 100, title: "Giữ sáng")
        let main = Self.item(Self.switchboard, x: 600, title: "SB")
        let both = reading(Self.occupantScan(left: [pill], right: [main]))
        guard case .stable(let pillKey) = both.identities.first else {
            Issue.record("the pill has no stable key")
            return
        }
        #expect(pillKey.name != nil)
        let inHidden = Arrangement(hidden: [pillKey], alwaysHidden: [Self.key(Self.switchboard)])
        #expect(both.hasAlwaysHiddenOccupants(saved: inHidden) == false)
        let unknown = Arrangement(alwaysHidden: [Self.key(Self.switchboard)])
        #expect(both.hasAlwaysHiddenOccupants(saved: unknown) == true)
    }

    @Test(
        "R3.f (review F16): an item known by its app's key alone counts only when the first key of the other form, reading Visible, Hidden, then Always hidden, is in Always hidden",
        .tags(.negative))
    func otherFormInThePlannersOrder() {
        let one = reading(Self.occupantScan(left: [Self.item(Self.switchboard, x: 100, title: "SB")]))
        guard case .stable(let key) = one.identities.first else {
            Issue.record("the item has no stable key")
            return
        }
        #expect(key.name == nil)
        let visibleFirst = Arrangement(
            visible: [Self.key(Self.switchboard, "a")], alwaysHidden: [Self.key(Self.switchboard, "b")])
        #expect(one.hasAlwaysHiddenOccupants(saved: visibleFirst) == false)
        let alwaysHiddenOnly = Arrangement(alwaysHidden: [Self.key(Self.switchboard, "b")])
        #expect(one.hasAlwaysHiddenOccupants(saved: alwaysHiddenOnly) == true)
    }
}
