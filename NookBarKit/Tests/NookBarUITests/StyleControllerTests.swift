import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The style's overlays over fakes (slice 11): which displays get one, where, when they hide, and what Settings edits.
@MainActor
@Suite("Style controller")
struct StyleControllerTests {
    @Test("R7.a: with Apple's look no overlay is made, and the launch says so with the windows at the menu level")
    func offMakesNothing() {
        let rig = StyleRig(.defaults)
        rig.controller.start()
        #expect(rig.overlays.isEmpty)
        #expect(rig.events.first == .started(on: false, overlays: 0, nookBarWindows: 0))
        // With the style off, an app coming forward reads no window list.
        let reads = rig.windows.reads
        rig.controller.rebuild(.appActivated)
        rig.controller.rebuild(.space)
        #expect(rig.windows.reads == reads)
        #expect(rig.controller.pendingCheck == nil)
    }

    @Test("R1.a, R1.b: one overlay per styled display at the menu level, on the 30 pt and the 33 pt bar, shown")
    func overlaysAtLaunch() async throws {
        let rig = StyleRig()
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        #expect(rig.overlays.map(\.level) == [24, 24])
        #expect(rig.overlays[0].overlayFrame == ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        #expect(rig.overlays[1].overlayFrame == ScreenRect(x: 2560, y: 1044, width: 1512, height: 33))
        // R2, INV3: ordered in, but painting nothing until the window list shows it behind its menu bar, which the
        // Window Server does some 50 ms after the order (2026-11-10).
        #expect(rig.overlays.allSatisfy { $0.isShown && !$0.isRevealed })
        await rig.controller.pendingCheck?.value
        #expect(rig.overlays.allSatisfy { $0.isRevealed })
        #expect(rig.sleeps.durations.first == .milliseconds(50))
        #expect(rig.overlays.allSatisfy { $0.looks.count == 1 && !$0.looks[0].animated })
        #expect(rig.overlays[0].looks[0].look == OverlayLook(style: StyleFixture.solid, barHeight: 30, darkBar: true))
        // The launch counts the windows of a NookBar at the menu level found before its own overlays.
        #expect(
            rig.events == [
                .overlays(2, of: 2, cause: .launch), .started(on: true, overlays: 2, nookBarWindows: 0),
                .order(behind: 2, of: 2),
            ])
    }

    @Test("R2.b, Q13: an overlay in front of its menu bar is hidden at once and logged once a session")
    func coveredIsHidden() async throws {
        let rig = StyleRig()
        rig.windows.inFront = [42]
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        await rig.controller.pendingCheck?.value
        #expect(rig.overlays[0].isShown && rig.overlays[0].isRevealed)
        #expect(!rig.overlays[1].isShown && !rig.overlays[1].isRevealed)
        #expect(rig.events.contains(.covered(display: 2, of: 2)))
        #expect(rig.events.contains(.order(behind: 1, of: 2)))
        #expect(rig.controller.coveredDisplays == [2])
        // The next rebuild tries again; still in front, it hides again without a second line.
        rig.controller.rebuild(.appActivated)
        await rig.controller.pendingCheck?.value
        #expect(rig.overlays[1].shows == 2)
        #expect(!rig.overlays[1].isShown)
        #expect(rig.events.count { $0 == .covered(display: 2, of: 2) } == 1)
        // Behind it at last, it stays, and Settings' notice goes.
        rig.windows.inFront = []
        rig.controller.rebuild(.appActivated)
        await rig.controller.pendingCheck?.value
        #expect(rig.overlays[1].isShown && rig.overlays[1].isRevealed)
        #expect(rig.controller.coveredDisplays.isEmpty)
    }

    @Test("an overlay the window list shows only after a few reads is looked for again, then painted")
    func lateListing() async throws {
        let rig = StyleRig()
        // Unlisted for its first four reads: the launch's two and the first two checks.
        rig.windows.unlisted = [42: 4]
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        await rig.controller.pendingCheck?.value
        #expect(rig.overlays[1].isShown && rig.overlays[1].isRevealed)
        #expect(rig.sleeps.durations.count >= 3)
        #expect(rig.events.contains(.order(behind: 2, of: 2)))
    }

    @Test(
        "R9.d: a window list that cannot be read during the order check hides every overlay at once, logged once",
        .tags(.negative))
    func unreadableWhileChecking() async throws {
        let rig = StyleRig()
        rig.windows.unlisted = [42: Int.max]
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        rig.windows.readable = false
        await rig.controller.pendingCheck?.value
        #expect(rig.overlays.allSatisfy { !$0.isShown && !$0.isRevealed })
        #expect(rig.events.count { $0 == .windowListUnreadable } == 1)
        #expect(!rig.events.contains(.notListed(display: 2, of: 2)))
        #expect(rig.sleeps.durations == [.milliseconds(50)])
    }

    @Test("an overlay the window list never shows is hidden after 500 ms and logged once", .tags(.negative))
    func neverListed() async throws {
        let rig = StyleRig()
        rig.windows.unlisted = [42: Int.max]
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        await rig.controller.pendingCheck?.value
        #expect(!rig.overlays[1].isShown && !rig.overlays[1].isRevealed)
        #expect(rig.sleeps.durations == Array(repeating: .milliseconds(50), count: 10))
        #expect(rig.events.contains(.notListed(display: 2, of: 2)))
        #expect(rig.overlays[0].isRevealed)
    }

    @Test("R9.c: a display whose menu bar window is gone has its overlay hidden, and shown again when it is back")
    func barHiddenAndBack() throws {
        let rig = StyleRig()
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        rig.windows.bars = [StyleFixture.externalBar]
        rig.controller.rebuild(.space)
        #expect(rig.overlays[0].isShown)
        #expect(!rig.overlays[1].isShown)
        #expect(rig.events.contains(.barHidden(display: 2, of: 2)))
        rig.windows.bars = [StyleFixture.externalBar, StyleFixture.builtInBar]
        rig.controller.rebuild(.spaceSettled)
        #expect(rig.overlays[1].isShown)
        #expect(rig.events.contains(.barShown(display: 2, of: 2)))
        // Showing it again is ordering, not a new look (Idempotency).
        #expect(rig.overlays[1].looks.count == 1)
    }

    @Test("R9.d: a window list that cannot be read hides every overlay, logged once while it lasts", .tags(.negative))
    func unreadableHidesAll() {
        let rig = StyleRig()
        rig.controller.start()
        rig.windows.readable = false
        rig.controller.rebuild(.appActivated)
        rig.controller.rebuild(.appActivated)
        #expect(rig.overlays.allSatisfy { !$0.isShown })
        #expect(rig.events.count { $0 == .windowListUnreadable } == 1)
    }

    @Test("R9.a: unplugging the external display closes its overlay and keeps the built-in display's")
    func unplug() throws {
        let rig = StyleRig()
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        rig.displays = [StyleFixture.builtIn]
        rig.windows.bars = [ScreenRect(x: 2560, y: 0, width: 1512, height: 33)]
        rig.controller.rebuild(.displays)
        #expect(rig.overlays[0].closed)
        #expect(!rig.overlays[1].closed)
        #expect(rig.overlays.count == 2)
        #expect(rig.events.contains(.overlays(1, of: 1, cause: .displays)))
    }

    @Test(
        "R9.b: two display changes in a row leave one overlay per display and draw nothing again",
        .tags(.negative))
    func twoChanges() {
        let rig = StyleRig()
        rig.controller.start()
        rig.controller.rebuild(.displays)
        rig.controller.rebuild(.displays)
        #expect(rig.overlays.count == 2)
        #expect(rig.open.count == 2)
        #expect(rig.overlays.allSatisfy { $0.looks.count == 1 })
        #expect(rig.controller.appliedAfterLaunch == 0)
    }

    @Test("R9.e: a change of Space looks at once and again 1 s later")
    func spaceChange() async {
        let rig = StyleRig()
        rig.controller.start()
        let reads = rig.windows.reads
        rig.controller.spaceChanged()
        #expect(rig.windows.reads > reads)
        let firstLook = rig.windows.reads
        await rig.controller.pendingLook?.value
        #expect(rig.sleeps.durations.contains(.seconds(1)))
        #expect(rig.windows.reads > firstLook)
    }

    @Test(
        "R1.d: a display whose menu bar hides itself gets no overlay, even with its bar window listed",
        .tags(.negative))
    func autoHide() throws {
        let rig = StyleRig()
        var hiding = StyleFixture.builtIn
        hiding.visibleFrame = hiding.frame
        rig.displays = [StyleFixture.external, hiding]
        rig.controller.start()
        try #require(rig.overlays.count == 1)
        #expect(rig.overlays.count == 1)
        #expect(rig.overlays[0].display.key == StyleFixture.externalKey)
        #expect(rig.events.contains(.overlays(1, of: 2, cause: .launch)))
    }

    @Test("R4: with styles per display, each display paints its own and a display never seen the shared one")
    func perDisplay() throws {
        var settings = StyleFixture.settings()
        let gradient = MenuBarStyle(fill: .gradient(.black, .white), shadow: true)
        settings.appearance.perDisplay = true
        settings.appearance.set(gradient, for: StyleFixture.builtInKey, name: "Built-in Retina Display")
        let rig = StyleRig(settings)
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        #expect(rig.overlays[0].looks[0].look.style == StyleFixture.solid)
        #expect(rig.overlays[1].looks[0].look.style == gradient)
        // The shadow adds 4 pt below the built-in display's 33 pt bar.
        #expect(rig.overlays[1].overlayFrame == ScreenRect(x: 2560, y: 1040, width: 1512, height: 37))
        #expect(rig.overlays[1].looks[0].look.barHeight == 33)
    }

    @Test("R8.a: picking Gradient in Settings saves it and starts every overlay's change at once")
    func editStartsAtOnce() {
        let rig = StyleRig()
        rig.controller.start()
        rig.controller.edit { $0.fill = $0.fill.changed(to: .gradient) }
        // The solid's colour carries over as the gradient's left colour.
        let expected = StyleFill.gradient(
            StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6), StyleFill.defaultSecondColor)
        #expect(rig.store.settings.appearance.shared.fill == expected)
        #expect(rig.overlays.allSatisfy { $0.looks.count == 2 && $0.looks[1].animated })
        #expect(rig.controller.appliedAfterLaunch == 2)
        #expect(rig.controller.transitions == 2)
    }

    @Test("with Reduce Motion an edit is drawn at once, with no transition")
    func reduceMotion() throws {
        let rig = StyleRig()
        rig.options.reduceMotion = true
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        rig.controller.edit { $0.borderWidth = 2 }
        #expect(rig.overlays.allSatisfy { $0.looks.count == 2 && !$0.looks[1].animated })
        #expect(rig.controller.transitions == 0)
    }

    @Test("R4: editing a display's own style touches only that display's overlay and entry")
    func editOneDisplay() throws {
        var settings = StyleFixture.settings()
        settings.appearance.perDisplay = true
        let rig = StyleRig(settings)
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        rig.controller.target = .display(StyleFixture.builtInKey)
        rig.controller.edit { $0.fill = .material(.hud) }
        #expect(rig.store.settings.appearance.ownStyle(for: StyleFixture.builtInKey)?.fill == .material(.hud))
        #expect(rig.store.settings.appearance.displays.first?.name == "Built-in Retina Display")
        #expect(rig.store.settings.appearance.shared == StyleFixture.solid)
        #expect(rig.overlays[0].looks.count == 1)
        #expect(rig.overlays[1].looks.last?.look.style.fill == .material(.hud))
    }

    @Test("R7.b: Use the macOS Look closes every overlay and keeps the displays' own styles off")
    func macOSLook() {
        var settings = StyleFixture.settings()
        settings.appearance.perDisplay = true
        settings.appearance.set(StyleFixture.solid, for: StyleFixture.builtInKey, name: nil)
        let rig = StyleRig(settings)
        rig.controller.start()
        rig.controller.useMacOSLook()
        #expect(rig.overlays.allSatisfy { $0.closed })
        #expect(rig.store.settings.appearance.shared == .macOSLook)
        #expect(!rig.store.settings.appearance.perDisplay)
        #expect(rig.store.settings.appearance.ownStyle(for: StyleFixture.builtInKey) == StyleFixture.solid)
    }

    @Test("R7.g: after Reset All Settings the style is Apple's look again and every overlay closes")
    func reset() {
        var settings = StyleFixture.settings()
        settings.appearance.perDisplay = true
        settings.appearance.set(StyleFixture.solid, for: StyleFixture.builtInKey, name: nil)
        let rig = StyleRig(settings)
        rig.controller.start()
        rig.store.update(.defaults)
        rig.controller.reloadSettings()
        #expect(rig.overlays.allSatisfy { $0.closed })
        #expect(rig.controller.settings.displays.isEmpty)
    }

    @Test("R7.c, R6.a: quitting closes every overlay and logs the looks applied after launch and the transitions")
    func stop() {
        let rig = StyleRig()
        rig.controller.start()
        rig.controller.rebuild(.appActivated)
        rig.controller.stop()
        #expect(rig.overlays.allSatisfy { $0.closed })
        #expect(rig.events.last == .closed(2, appliedAfterLaunch: 0, transitions: 0))
        #expect(rig.events.last?.logLine == "Style overlays closed: 2; looks applied after launch: 0, transitions: 0")
    }

    @Test("R6.a: nothing changes, nothing is drawn again and no display link runs", .tags(.negative))
    func idle() throws {
        let rig = StyleRig()
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        for cause in [StyleCause.appActivated, .space, .spaceSettled, .wake, .displays] {
            rig.controller.rebuild(cause)
        }
        #expect(rig.controller.appliedAfterLaunch == 0)
        #expect(!rig.controller.isTransitioning)
        #expect(rig.overlays.allSatisfy { $0.looks.count == 1 })
    }

    @Test("a bar that turns light gives the overlays the light look")
    func barAppearance() throws {
        let rig = StyleRig()
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        rig.darkBar = false
        rig.controller.rebuild(.appActivated)
        #expect(rig.overlays.allSatisfy { $0.looks.last?.look.darkBar == false })
    }

    @Test("R7.f: Copy Diagnostics' line counts the overlays and the hidden ones")
    func diagnostics() {
        let rig = StyleRig()
        rig.windows.bars = [StyleFixture.externalBar]
        rig.controller.start()
        #expect(
            rig.controller.diagnostics
                == StyleDiagnostics(on: true, fill: .solid, perDisplay: false, overlays: 2, displays: 2, hidden: 1))
        let off = StyleRig(.defaults)
        #expect(off.controller.diagnostics.line == "Style: off")
    }

    /// Three named items on the main display's bar, as a scan gives them (R4 of slice 14).
    private static func threeItems(trusted: Bool = true, x: Double = 2000) -> MenuBarReading {
        var scan = BarFixture.scan([
            BarFixture.item("com.example.a", x: x, app: "A"),
            BarFixture.item("com.example.b", x: x + 30, width: 40, app: "B"),
            BarFixture.item("com.example.c", x: x + 80, width: 22, app: "C"),
        ])
        scan.trusted = trusted
        return MenuBarReading(scan: scan, readAt: .now, readDate: Date())
    }

    private static func pillsOn() -> StyleRig {
        var settings = StyleFixture.settings()
        settings.appearance.pills = true
        return StyleRig(settings)
    }

    @Test(
        "R4.a: with Pills on, three items read with Accessibility draw three pills on their display's overlay and project to secondary displays"
    )
    func pillsDrawn() throws {
        let rig = Self.pillsOn()
        rig.controller.start()
        try #require(rig.overlays.count == 2)
        // Before the first reading no frame is known: nothing is drawn, and no note shows yet.
        #expect(rig.overlays.allSatisfy { $0.looks.last?.look.pills == [] })
        #expect(!rig.controller.notes.contains(.pillsNeedAccessibility))
        rig.controller.itemsRead(Self.threeItems(), trusted: true)
        #expect(
            rig.overlays[0].looks.last?.look.pills == [
                ScreenRect(x: 1998, y: 2, width: 28, height: 26), ScreenRect(x: 2028, y: 2, width: 44, height: 26),
                ScreenRect(x: 2078, y: 2, width: 26, height: 26),
            ])
        // Main-display items (560, 530, 480 pt from right edge) project onto the 1512 pt built-in display right of its notch.
        #expect(
            rig.overlays[1].looks.last?.look.pills == [
                ScreenRect(x: 950, y: 2, width: 28, height: 29), ScreenRect(x: 980, y: 2, width: 44, height: 29),
                ScreenRect(x: 1030, y: 2, width: 26, height: 29),
            ])
        #expect(rig.events.contains(.pills(6, displays: 2)))
        // The same frames again draw nothing again.
        let looks = rig.overlays.map(\.looks.count)
        rig.controller.itemsRead(Self.threeItems(), trusted: true)
        #expect(rig.overlays.map(\.looks.count) == looks)
    }

    @Test(
        "R1: zone toggles keep visible pills and Split Bar right capsule solid while scheduling one 300 ms settle read")
    func pillsAfterZoneChange() async throws {
        let rig = Self.pillsOn()
        rig.controller.start()
        rig.controller.itemsRead(Self.threeItems(), trusted: true)
        var reads = 0
        rig.controller.readBar = {
            reads += 1
            return Self.threeItems(x: 1500)
        }
        // Expanding (unhide) keeps existing visible pills on screen instead of flashing empty.
        rig.controller.zonesChanged()
        #expect(rig.overlays[0].looks.last?.look.pills?.count == 3)
        #expect(reads == 0)
        // A second change before the wait ends waits again: still one reading.
        rig.controller.zonesChanged()
        await rig.controller.pendingPillRead?.value
        #expect(reads == 1)
        #expect(rig.sleeps.durations.contains(.milliseconds(300)))
        #expect(rig.overlays[0].looks.last?.look.pills?.first == ScreenRect(x: 1498, y: 2, width: 28, height: 26))

        // Collapsing left of 2030 (b at 2030, a at 2000..<2024) prunes only collapsed items on main display,
        // keeping icon/visible pills (2030, 2080) and secondary-display items (x: 2650) solid.
        var multiScan = BarFixture.scan([
            BarFixture.item("com.example.a", x: 2000, app: "A"),
            BarFixture.item("com.example.b", x: 2030, width: 40, app: "B"),
            BarFixture.item("com.example.c", x: 2080, width: 22, app: "C"),
            BarFixture.item("com.example.d", x: 2650, width: 24, app: "D"),
        ])
        multiScan.trusted = true
        rig.controller.itemsRead(MenuBarReading(scan: multiScan, readAt: .now, readDate: Date()), trusted: true)
        rig.controller.zonesChanged(pruning: StyleController.CollapsedRegion(xRange: 0...2560, beforeX: 2030))
        #expect(
            rig.overlays[0].looks.last?.look.pills == [
                ScreenRect(x: 2028, y: 2, width: 44, height: 26),
                ScreenRect(x: 2078, y: 2, width: 26, height: 26),
            ])
        await rig.controller.pendingPillRead?.value

        // Obsidian Split (splitBar) never loses its right capsule on collapse or expand.
        var splitSettings = StyleFixture.settings(StylePreset.obsidianSplit.style)
        splitSettings.appearance.layoutMode = .splitBar
        let splitRig = StyleRig(splitSettings)
        splitRig.controller.readBar = { nil as MenuBarReading? }
        splitRig.controller.start()
        splitRig.controller.menusEndChanged(380)
        splitRig.controller.itemsRead(Self.threeItems(), trusted: true)
        #expect(splitRig.overlays[0].looks.last?.look.pills?.count == 2)

        splitRig.controller.zonesChanged(pruning: StyleController.CollapsedRegion(xRange: 0...2560, beforeX: 2030))
        let splitCollapsed = try #require(splitRig.overlays[0].looks.last?.look.pills)
        #expect(splitCollapsed.count == 2)
        if splitCollapsed.count == 2 {
            #expect(splitCollapsed[1].minX >= 2020)
        }

        splitRig.controller.zonesChanged()
        #expect(splitRig.overlays[0].looks.last?.look.pills?.count == 2)
    }

    @Test("R4.c: a zone change while the pills' reading is on its way drops that reading", .tags(.negative))
    func pillReadCancelled() async {
        let rig = Self.pillsOn()
        rig.controller.start()
        var reads = 0
        rig.controller.readBar = { [weak controller = rig.controller] in
            reads += 1
            if reads == 1 {
                // The zones change again while the first reading is on its way.
                controller?.zonesChanged()
                return Self.threeItems(x: 900)
            }
            return Self.threeItems(x: 1500)
        }
        rig.controller.zonesChanged()
        let first = rig.controller.pendingPillRead
        await first?.value
        await rig.controller.pendingPillRead?.value
        #expect(reads == 2)
        #expect(!rig.overlays[0].looks.contains { $0.look.pills?.first?.x == 898 })
        #expect(rig.overlays[0].looks.last?.look.pills?.first == ScreenRect(x: 1498, y: 2, width: 28, height: 26))
    }

    @Test(
        "R4.d: with Pills on and the scanner not trusted, no pill and no bar is drawn, and Settings says why",
        .tags(.negative))
    func pillsUntrusted() throws {
        let rig = Self.pillsOn()
        rig.controller.start()
        rig.controller.itemsRead(Self.threeItems(trusted: false), trusted: false)
        try #require(rig.overlays.count == 2)
        #expect(rig.overlays.allSatisfy { $0.looks.last?.look.pills == [] })
        #expect(rig.controller.notes.contains(.pillsNeedAccessibility))
        #expect(rig.events.contains(.pills(0, displays: 0)))
        #expect(!rig.events.contains { if case .pills(let count, _) = $0 { count > 0 } else { false } })
    }

    @Test("R4: turning Pills on saves it and draws the last reading's pills; off paints the bar again")
    func pillsToggle() throws {
        let rig = StyleRig()
        rig.controller.start()
        rig.controller.itemsRead(Self.threeItems(), trusted: true)
        try #require(rig.overlays.count == 2)
        #expect(rig.overlays[0].looks.last?.look.pills == nil)
        rig.controller.setPills(true)
        #expect(rig.store.settings.appearance.pills)
        #expect(rig.overlays[0].looks.last?.look.pills?.count == 3)
        rig.controller.setPills(false)
        #expect(!rig.store.settings.appearance.pills)
        #expect(rig.overlays[0].looks.last?.look.pills == nil)
    }

    @Test("U2: with Pills off a zone change reads nothing, and a reading draws nothing again", .tags(.negative))
    func pillsOffReadNothing() {
        let rig = StyleRig()
        rig.controller.start()
        var reads = 0
        rig.controller.readBar = {
            reads += 1
            return nil
        }
        let looks = rig.overlays.map(\.looks.count)
        rig.controller.zonesChanged()
        rig.controller.itemsRead(Self.threeItems(), trusted: true)
        #expect(rig.controller.pendingPillRead == nil)
        #expect(reads == 0)
        #expect(rig.overlays.map(\.looks.count) == looks)
        #expect(!rig.events.contains { if case .pills = $0 { true } else { false } })
    }

    @Test(
        "SPEC-002 R1.b, R1.c: blackoutNotch alone creates an overlay only on the notched display and uses 0 luminance backdrop",
        .tags(.negative))
    func notchBlackoutOnlyOnNotchedDisplay() async throws {
        let rig = StyleRig(StyleFixture.settings(MenuBarStyle(blackoutNotch: true)))
        rig.controller.start()
        try #require(rig.overlays.count == 1)
        #expect(rig.overlays[0].display.key == StyleFixture.builtInKey)
        #expect(rig.overlays[0].looks.last?.look.blackoutNotch == true)
        #expect(rig.events.contains(.started(on: true, overlays: 1, nookBarWindows: 0)))

        // Unplugging the notched display leaves only the external display: overlay closes and diagnostics.on is false.
        rig.displays = [StyleFixture.external]
        rig.windows.bars = [StyleFixture.externalBar]
        rig.controller.rebuild(.displays)
        #expect(rig.overlays[0].closed)
        #expect(!rig.controller.diagnostics.on)

        // External display with active fill + blackoutNotch = true still getsOverlayLook.blackoutNotch == false (INV2).
        let both = StyleRig(
            StyleFixture.settings(
                MenuBarStyle(fill: .solid(StyleColor(red: 1, green: 1, blue: 1, alpha: 0.5)), blackoutNotch: true)))
        both.displays = [StyleFixture.external, StyleFixture.builtIn]
        both.wallpaper.samples[StyleFixture.externalKey] = .luminance(0.8)
        both.wallpaper.samples[StyleFixture.builtInKey] = .luminance(0.8)
        both.controller.start()
        try #require(both.overlays.count == 2)
        #expect(both.overlays[0].looks.last?.look.blackoutNotch == false)
        #expect(both.overlays[1].looks.last?.look.blackoutNotch == true)
        // Contrast on builtIn uses 0.0 luminance without sampling builtIn's wallpaper!
        both.controller.target = .display(StyleFixture.builtInKey)
        both.controller.setPerDisplay(true)
        both.controller.target = .display(StyleFixture.builtInKey)
        await both.controller.refreshContrast()
        #expect(!both.wallpaper.requests.contains { $0.display == StyleFixture.builtInKey })
    }

    @Test(
        "SPEC-002 R2.a, R2.c: Split Bar updates capsules on menusEndChanged, itemsRead and zonesChanged, and warns when untrusted",
        .tags(.negative))
    func splitBarUpdatesAndUntrusted() async throws {
        let rig = StyleRig()
        var splitCallbacks = 0
        rig.controller.onSplitBarEnabled = { splitCallbacks += 1 }
        rig.controller.start()
        rig.controller.itemsRead(Self.threeItems(x: 1980), trusted: true)
        rig.controller.menusEndChanged(420)
        rig.controller.edit {
            $0.horizontalInset = 6
            $0.verticalInset = 2
        }
        rig.controller.setLayoutMode(.splitBar)
        #expect(splitCallbacks == 1)
        #expect(
            rig.overlays[0].looks.last?.look.pills == [
                ScreenRect(x: 6, y: 2, width: 422, height: 26),
                ScreenRect(x: 1972, y: 2, width: 582, height: 26),
            ])
        let countBefore = rig.controller.appliedAfterLaunch
        rig.controller.menusEndChanged(420)
        #expect(rig.controller.appliedAfterLaunch == countBefore)
        rig.controller.menusEndChanged(480)
        #expect(rig.overlays[0].looks.last?.look.pills?.first == ScreenRect(x: 6, y: 2, width: 482, height: 26))

        // Untrusted scanner clears capsules and reports .splitNeedsAccessibility (R2.c).
        rig.controller.itemsRead(Self.threeItems(trusted: false), trusted: false)
        #expect(rig.overlays[0].looks.last?.look.pills == [])
        #expect(rig.controller.notes.contains(.splitNeedsAccessibility))
    }

    @Test(
        "SPEC-002 R3.a, R3.b, R4.a: applyPreset respects target (.shared vs .display) and applyProfileAppearance overrides perDisplay"
    )
    func presetsAndProfileAppearance() throws {
        let rig = StyleRig(.defaults)
        rig.controller.start()
        rig.controller.applyPreset(.obsidianSplit)
        #expect(rig.controller.settings.layoutMode == .splitBar)
        #expect(rig.controller.settings.shared == StylePreset.obsidianSplit.style)
        #expect(rig.open.count == 2)

        rig.controller.setPerDisplay(true)
        rig.controller.select(.display(StyleFixture.builtInKey))
        rig.controller.applyPreset(.notchStealth)
        #expect(rig.controller.settings.ownStyle(for: StyleFixture.builtInKey) == StylePreset.notchStealth.style)
        #expect(rig.controller.settings.shared == StylePreset.obsidianSplit.style)
        #expect(rig.controller.settings.layoutMode == .splitBar)
        #expect(rig.controller.settings.perDisplay)

        // applyProfileAppearance sets shared, layoutMode, and turns perDisplay off (R4.a).
        let profileLook = ProfileAppearance(style: StylePreset.warmSunset.style, layoutMode: .fullBar)
        rig.controller.applyProfileAppearance(profileLook)
        #expect(rig.controller.settings.shared == StylePreset.warmSunset.style)
        #expect(rig.controller.settings.layoutMode == .fullBar)
        #expect(!rig.controller.settings.perDisplay)
        #expect(rig.controller.target == .shared)

        // applyPreset(.macOSLook) on .shared resets to Apple's look and closes overlays (R3.a).
        rig.controller.applyPreset(.macOSLook)
        #expect(rig.controller.settings.shared == .macOSLook)
        #expect(rig.controller.settings.layoutMode == .fullBar)
        #expect(rig.open.isEmpty)

        // reloadSettings fires onSplitBarEnabled only when layoutMode is .splitBar.
        var splitCallbacks = 0
        rig.controller.onSplitBarEnabled = { splitCallbacks += 1 }
        rig.controller.reloadSettings()
        #expect(splitCallbacks == 0)
        var updated = rig.store.settings
        updated.appearance.layoutMode = .splitBar
        rig.store.update(updated)
        rig.controller.reloadSettings()
        #expect(splitCallbacks == 1)
    }

    @Test("switching from fullBar to splitBar after zonesChanged refreshes stale itemFrames and fires onStyleChanged")
    func staleItemFramesRefreshOnSplitBarSwitch() async {
        let rig = StyleRig(StyleFixture.settings(StylePreset.studioCobalt.style))
        var styleChanges = 0
        rig.controller.onStyleChanged = { styleChanges += 1 }
        var readCalls = 0
        let collapsedReading = MenuBarReading(
            scan: MenuBarScan(
                trusted: true, apps: [],
                items: [
                    ScannedItem(
                        reading: ItemReading(
                            bundleIdentifier: "com.example.one", identifier: "one", title: nil, description: nil,
                            frame: ScreenRect(x: 2400, y: 4, width: 22, height: 22)),
                        appName: "One")
                ],
                droppedElements: 0, duration: .milliseconds(5)),
            readAt: .now, readDate: Date(timeIntervalSinceReferenceDate: 0))
        rig.controller.readBar = {
            readCalls += 1
            return collapsedReading
        }
        rig.controller.start()
        // Full scan with expanded items ran while in .fullBar, then zones collapsed while still in .fullBar:
        rig.controller.itemsRead(Self.threeItems(trusted: true), trusted: true)
        rig.controller.zonesChanged()
        #expect(readCalls == 0)

        // Switching to .splitBar must refresh via readBar instead of keeping ghost frames from the expanded scan!
        rig.controller.setLayoutMode(.splitBar)
        #expect(styleChanges == 1)
        await rig.controller.pendingPillRead?.value
        #expect(readCalls == 1)
        // Right capsule starts at 2400 - 8 = 2392; studioCobalt has horizontalInset=6, verticalInset=2 -> width 162, height 26!
        #expect(rig.overlays[0].looks.last?.look.pills?.last == ScreenRect(x: 2392, y: 2, width: 162, height: 26))

        // R2-1: When already in .splitBar with Fill: None (mayPaint == false) and zonesChanged() marks frames stale,
        // enabling a fill via edit(_:) refreshes stale itemFrames!
        var emptySplitSettings = NookBarSettings.defaults
        emptySplitSettings.appearance = StyleSettings(shared: .macOSLook, layoutMode: .splitBar)
        let emptySplit = StyleRig(emptySplitSettings)
        var editReads = 0
        emptySplit.controller.readBar = {
            editReads += 1
            return collapsedReading
        }
        emptySplit.controller.start()
        emptySplit.controller.itemsRead(Self.threeItems(trusted: true), trusted: true)
        emptySplit.controller.zonesChanged()
        #expect(editReads == 0)
        emptySplit.controller.edit { $0.fill = StylePreset.studioCobalt.style.fill }
        await emptySplit.controller.pendingPillRead?.value
        #expect(editReads == 1)

        // R1.a, R1.b, R2.a: Picking Split Bar or Pills from UI while Fill is None & Border is 0 auto-seeds a visible glass surface!
        let uiRig = StyleRig(.defaults)
        uiRig.controller.start()
        #expect(!uiRig.controller.hasVisibleSurface)
        uiRig.controller.selectLayoutMode(.splitBar)
        #expect(uiRig.controller.settings.layoutMode == .splitBar)
        #expect(uiRig.controller.hasVisibleSurface)
        #expect(uiRig.controller.editedStyle.fill != .none)
        #expect(uiRig.controller.editedStyle.cornerRadius >= 10)
    }

    // MARK: - Readings without NookBar's items, and motion (ADR-FURL-2026-11-26-005, -007, SPEC-FURL-2026-11-28-001)

    /// A trusted reading with NookBar's icon and three items from x on.
    private static func withOwn(x: Double = 2000) -> MenuBarReading {
        MenuBarReading(
            scan: BarFixture.scan([
                BarFixture.control(.icon, x: x - 30),
                BarFixture.item("com.example.a", x: x, app: "A"),
                BarFixture.item("com.example.b", x: x + 30, width: 40, app: "B"),
                BarFixture.item("com.example.c", x: x + 80, width: 22, app: "C"),
            ]), readAt: .now, readDate: Date())
    }

    /// A trusted reading that holds only Control Center's clock, as macOS answers under ⌘⇧4.
    private static func ownless() -> MenuBarReading {
        MenuBarReading(
            scan: BarFixture.scan([
                BarFixture.item(
                    "com.apple.controlcenter", x: 2450, width: 96, identifier: "com.apple.menuextra.clock",
                    app: "Control Center")
            ]), readAt: .now, readDate: Date())
    }

    private static func readAgainEvents(_ rig: StyleRig) -> [StyleEvent] {
        rig.events.filter { if case .pillsReadAgain = $0 { true } else { false } }
    }

    @Test("R2.a, R2.b: a reading without NookBar's items keeps the pills, reads again at most 3 times, then is taken")
    func ownlessReadingsAreReadAgainThreeTimesThenTaken() async {
        let rig = Self.pillsOn()
        var reads = 0
        rig.controller.readBar = {
            reads += 1
            return Self.ownless()
        }
        rig.controller.expectsOwnItemInReading = { true }
        rig.controller.start()
        rig.controller.itemsRead(Self.withOwn(), trusted: true)
        // NookBar's icon draws a pill too: four in all.
        let kept = rig.overlays[0].looks.last?.look.pills
        #expect(kept?.count == 4)

        rig.controller.itemsRead(Self.ownless(), trusted: true)
        #expect(rig.overlays[0].looks.last?.look.pills == kept)
        for _ in 0..<6 {
            await rig.controller.pendingPillRead?.value
        }
        // R2.b: three reads again, each logged, and the fourth reading without NookBar's items is taken.
        #expect(reads == 3)
        #expect(
            Self.readAgainEvents(rig) == [
                .pillsReadAgain(1, of: 3), .pillsReadAgain(2, of: 3), .pillsReadAgain(3, of: 3),
            ])
        #expect(rig.overlays[0].looks.last?.look.pills?.count == 1)

        // The episode lasts: a zone change and another reading from outside are taken with no read again.
        rig.controller.zonesChanged()
        await rig.controller.pendingPillRead?.value
        rig.controller.itemsRead(Self.ownless(), trusted: true)
        await rig.controller.pendingPillRead?.value
        #expect(reads == 4)
        #expect(Self.readAgainEvents(rig).count == 3)

        // A reading with NookBar's items ends the episode, so the next one without them is read again.
        rig.controller.itemsRead(Self.withOwn(), trusted: true)
        rig.controller.itemsRead(Self.ownless(), trusted: true)
        #expect(Self.readAgainEvents(rig).count == 4)
    }

    @Test("R2.c: an incomplete reading that holds NookBar's items moves the pills at once and reads nothing more")
    func incompleteReadingsAreTakenAtOnce() async {
        let rig = Self.pillsOn()
        var reads = 0
        rig.controller.readBar = {
            reads += 1
            return nil
        }
        rig.controller.expectsOwnItemInReading = { true }
        rig.controller.start()
        rig.controller.itemsRead(Self.withOwn(), trusted: true)
        var scan = Self.withOwn(x: 1900).scan
        scan.apps.append(
            AppScan(
                target: ScanTarget(processIdentifier: 99, bundleIdentifier: "com.example.slow", name: "Slow"),
                outcome: .timedOut))
        let incomplete = MenuBarReading(scan: scan, readAt: .now, readDate: Date())
        #expect(!incomplete.isComplete)
        rig.controller.itemsRead(incomplete, trusted: true)
        await rig.controller.pendingPillRead?.value
        #expect(rig.overlays[0].looks.last?.look.pills?.contains { $0.minX == 1898 } == true)
        #expect(reads == 0)
        #expect(Self.readAgainEvents(rig).isEmpty)
    }

    @Test(
        "R12: Split Bar redraws readings and app switches at once, morphs a zone change, and snaps a change of capsule count",
        .tags(.negative))
    func splitBarMovesOnlyWithZoneChanges() async throws {
        let rig = StyleRig(.defaults)
        rig.controller.start()
        rig.controller.applyPreset(.obsidianSplit)
        await rig.controller.pendingCheck?.value
        try #require(rig.overlays.count == 2)
        #expect(rig.overlays[0].isShown)

        rig.controller.menusEndChanged(420)
        rig.controller.itemsRead(Self.threeItems(x: 1620), trusted: true)
        // R12.a (neg): a reading and an app switch with the style unchanged move the capsules without a transition.
        var count = rig.overlays[0].looks.count
        rig.controller.itemsRead(Self.threeItems(x: 1640), trusted: true)
        #expect(rig.overlays[0].looks.count == count + 1)
        #expect(rig.overlays[0].looks.last?.animated == false)
        count = rig.overlays[0].looks.count
        rig.controller.menusEndChanged(600)
        #expect(rig.overlays[0].looks.count == count + 1)
        #expect(rig.overlays[0].looks.last?.animated == false)

        // R12.b: Hidden opening keeps two capsules, so they morph.
        rig.controller.readBar = { Self.threeItems(x: 1500) }
        count = rig.overlays[0].looks.count
        rig.controller.zonesChanged()
        await rig.controller.pendingPillRead?.value
        #expect(rig.overlays[0].looks.count == count + 1)
        #expect(rig.overlays[0].looks.last?.look.pills?.count == 2)
        #expect(rig.overlays[0].looks.last?.animated == true)

        // R12.c (neg): Hidden collapsing past every item leaves one capsule: it is drawn at once, never cross-faded.
        count = rig.overlays[0].looks.count
        rig.controller.zonesChanged(pruning: StyleController.CollapsedRegion(xRange: 1200...1980, beforeX: 1980))
        #expect(rig.overlays[0].looks.count == count + 1)
        #expect(rig.overlays[0].looks.last?.look.pills?.count == 1)
        #expect(rig.overlays[0].looks.last?.animated == false)

        // With Reduce Motion on, a zone change snaps too.
        rig.options.reduceMotion = true
        rig.controller.accessibilityOptionsChanged()
        rig.controller.readBar = { Self.threeItems(x: 1500) }
        rig.controller.zonesChanged()
        await rig.controller.pendingPillRead?.value
        #expect(rig.overlays[0].looks.last?.animated == false)
    }

    @Test("fx-47: a reading from elsewhere that comes before the zone change's own read still morphs the capsules")
    func anOutsideReadingAfterAZoneChangeMorphs() async throws {
        let rig = StyleRig(.defaults)
        rig.controller.start()
        rig.controller.applyPreset(.obsidianSplit)
        await rig.controller.pendingCheck?.value
        try #require(rig.overlays.count == 2)
        rig.controller.menusEndChanged(420)
        rig.controller.itemsRead(Self.threeItems(x: 1620), trusted: true)

        rig.controller.readBar = { Self.threeItems(x: 1500) }
        let count = rig.overlays[0].looks.count
        rig.controller.zonesChanged()
        // The scan that showing every zone starts answers first, from outside the controller.
        rig.controller.itemsRead(Self.threeItems(x: 1500), trusted: true)
        #expect(rig.overlays[0].looks.count == count + 1)
        #expect(rig.overlays[0].looks.last?.animated == true)
        // The zone change's own read then finds the same frames and draws nothing more.
        await rig.controller.pendingPillRead?.value
        #expect(rig.overlays[0].looks.count == count + 1)
        // A later reading with the zones unchanged moves the capsules without a transition again.
        rig.controller.itemsRead(Self.threeItems(x: 1520), trusted: true)
        #expect(rig.overlays[0].looks.last?.animated == false)
    }
}
