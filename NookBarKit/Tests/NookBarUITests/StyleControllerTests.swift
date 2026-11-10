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
}
