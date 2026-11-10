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

    @Test("R4.a: with Pills on, three items read with Accessibility draw three pills on their display's overlay")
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
        #expect(rig.overlays[1].looks.last?.look.pills == [])
        #expect(rig.events.contains(.pills(3, displays: 1)))
        // The same frames again draw nothing again.
        let looks = rig.overlays.map(\.looks.count)
        rig.controller.itemsRead(Self.threeItems(), trusted: true)
        #expect(rig.overlays.map(\.looks.count) == looks)
    }

    @Test("R4.c: a zone change hides the pills at once, and one reading 300 ms after the last change draws them again")
    func pillsAfterZoneChange() async throws {
        let rig = Self.pillsOn()
        rig.controller.start()
        rig.controller.itemsRead(Self.threeItems(), trusted: true)
        var reads = 0
        rig.controller.readBar = {
            reads += 1
            return Self.threeItems(x: 1500)
        }
        rig.controller.zonesChanged()
        #expect(rig.overlays[0].looks.last?.look.pills == [])
        #expect(reads == 0)
        // A second change before the wait ends waits again: still one reading.
        rig.controller.zonesChanged()
        await rig.controller.pendingPillRead?.value
        #expect(reads == 1)
        #expect(rig.sleeps.durations.contains(.milliseconds(300)))
        #expect(rig.overlays[0].looks.last?.look.pills?.first == ScreenRect(x: 1498, y: 2, width: 28, height: 26))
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
}
