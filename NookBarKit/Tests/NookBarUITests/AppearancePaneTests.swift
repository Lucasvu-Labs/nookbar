import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// What Settings › Appearance shows (STYLE-06, STYLE-10, STYLE-13, STYLE-14; R5, R8, R10 to R12 of slice 11), through the
/// rows its view draws from.
@MainActor
@Suite("Appearance pane")
struct AppearancePaneTests {
    private func rows(_ rig: StyleRig) -> [AppearanceRow] {
        AppearanceRow.rows(for: rig.controller)
    }

    @Test("Apple's look shows the fill picker, the shape and Use the macOS Look, and no colour well")
    func macOSLook() {
        let rig = StyleRig(.defaults)
        rig.controller.start()
        let rows = rows(rig)
        #expect(rows.first == .perDisplay)
        #expect(rows.contains(.fill))
        #expect(!rows.contains { if case .color = $0 { true } else { false } })
        #expect(rows.contains(.radius) && rows.contains(.borderWidth) && rows.contains(.shadow))
        #expect(!rows.contains(.borderColor))
        #expect(rows.last == .macOSLook)
    }

    @Test("R8.a: picking Gradient shows two colour wells, left and right")
    func gradientWells() {
        let rig = StyleRig()
        rig.controller.start()
        rig.controller.edit { $0.fill = $0.fill.changed(to: .gradient) }
        let wells = rows(rig).filter { if case .color = $0 { true } else { false } }
        #expect(wells == [.color(0), .color(1)])
    }

    @Test("a border wider than 0 shows its colour well")
    func borderColor() {
        let rig = StyleRig()
        rig.controller.start()
        rig.controller.edit { $0.borderWidth = 1.5 }
        #expect(rows(rig).contains(.borderColor))
    }

    @Test("R5.a, R11: a translucent white over a light wallpaper warns with its ratio, and the style still applies")
    func contrastWarning() async {
        let rig = StyleRig()
        rig.wallpaper.samples[StyleFixture.externalKey] = .luminance(0.8)
        rig.wallpaper.samples[StyleFixture.builtInKey] = .luminance(0.8)
        rig.controller.start()
        rig.controller.edit { $0.fill = .solid(StyleColor(red: 1, green: 1, blue: 1, alpha: 0.5)) }
        await rig.controller.pendingContrast?.value
        #expect(rig.wallpaper.requests.first { $0.display == StyleFixture.externalKey }?.barHeight == 30)
        #expect(rows(rig).contains(.contrastWarning(1.1)))
        // R5.e: the warning blocks nothing; the next edit applies too.
        #expect(rig.overlays.allSatisfy { $0.looks.last?.look.style.fill == .solid(StyleColor.white.withAlpha(0.5)) })
        rig.controller.edit { $0.fill = .solid(StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.8)) }
        await rig.controller.pendingContrast?.value
        #expect(!rows(rig).contains { if case .contrastWarning = $0 { true } else { false } })
    }

    @Test("R11: the shared style warns with the worst of the wallpapers of the displays it paints")
    func sharedWorst() async {
        let rig = StyleRig()
        rig.wallpaper.samples[StyleFixture.externalKey] = .luminance(0)
        rig.wallpaper.samples[StyleFixture.builtInKey] = .luminance(0.8)
        rig.controller.start()
        rig.controller.edit { $0.fill = .solid(StyleColor.white.withAlpha(0.5)) }
        await rig.controller.pendingContrast?.value
        #expect(Set(rig.wallpaper.requests.map(\.display)) == [StyleFixture.externalKey, StyleFixture.builtInKey])
        #expect(rows(rig).contains(.contrastWarning(1.1)))
    }

    @Test("R11: edits reuse each display's sample; showing the pane reads the wallpapers again")
    func sampleReused() async {
        let rig = StyleRig()
        rig.wallpaper.samples[StyleFixture.externalKey] = .luminance(0.8)
        rig.wallpaper.samples[StyleFixture.builtInKey] = .luminance(0.8)
        rig.controller.start()
        rig.controller.edit { $0.fill = .solid(StyleColor.white.withAlpha(0.5)) }
        await rig.controller.pendingContrast?.value
        let first = rig.wallpaper.requests.count
        #expect(first == 2)
        rig.controller.edit { $0.cornerRadius = 6 }
        await rig.controller.pendingContrast?.value
        rig.controller.edit { $0.fill = .solid(StyleColor.white.withAlpha(0.6)) }
        await rig.controller.pendingContrast?.value
        #expect(rig.wallpaper.requests.count == first)
        rig.controller.paneShown()
        await rig.controller.pendingContrast?.value
        #expect(rig.wallpaper.requests.count == first + 2)
    }

    @Test("R5.c: a material over a wallpaper that cannot be read shows no warning", .tags(.negative))
    func unknownBackdrop() async {
        let rig = StyleRig(StyleFixture.settings(MenuBarStyle(fill: .material(.menu))))
        rig.controller.start()
        await rig.controller.refreshContrast()
        #expect(rig.controller.contrast == .unknown)
        #expect(!rows(rig).contains { if case .contrastWarning = $0 { true } else { false } })
    }

    @Test("an opaque fill needs no wallpaper", .tags(.negative))
    func opaqueFillSamplesNothing() async {
        let rig = StyleRig(StyleFixture.settings(MenuBarStyle(fill: .solid(.black))))
        rig.controller.start()
        await rig.controller.refreshContrast()
        #expect(rig.wallpaper.requests.isEmpty)
    }

    @Test("R10.a, R10.b: with Reduce Transparency a material shows the opaque note, which goes when it is turned off")
    func opaqueNote() {
        let rig = StyleRig(StyleFixture.settings(MenuBarStyle(fill: .material(.sidebar))))
        rig.options.reduceTransparency = true
        rig.controller.start()
        rig.controller.paneShown()
        #expect(rows(rig).contains(.opaqueNote))
        rig.options.reduceTransparency = false
        rig.controller.accessibilityOptionsChanged()
        #expect(!rows(rig).contains(.opaqueNote))
    }

    @Test("R10.c: with both options off, as on this Mac, no note shows", .tags(.negative))
    func noNote() {
        let rig = StyleRig(StyleFixture.settings(MenuBarStyle(fill: .material(.sidebar))))
        rig.controller.start()
        rig.controller.paneShown()
        #expect(!rows(rig).contains(.opaqueNote))
    }

    @Test("R12.b: Liquid Glass with Increase Contrast on shows the opaque note")
    func glassNote() {
        let rig = StyleRig(StyleFixture.settings(MenuBarStyle(fill: .glass(.clear, tint: nil))))
        rig.options.increaseContrast = true
        rig.controller.start()
        rig.controller.paneShown()
        #expect(rows(rig).contains(.opaqueNote))
        #expect(rows(rig).contains(.glass))
        #expect(rows(rig).contains(.tint))
    }

    @Test("R4: styles per display show the display picker with the displays connected and those saved")
    func displayPicker() {
        var settings = StyleFixture.settings()
        let away = DisplayKey(uuid: "0F0F0F0F-0000-4000-8000-000000000001")!
        settings.appearance.set(StyleFixture.solid, for: away, name: "LG HDR 4K")
        let rig = StyleRig(settings)
        rig.controller.start()
        #expect(!rows(rig).contains(.displayPicker))
        rig.controller.setPerDisplay(true)
        #expect(rows(rig).contains(.displayPicker))
        #expect(
            rig.controller.displayChoices.map(\.key) == [StyleFixture.externalKey, StyleFixture.builtInKey, away])
        #expect(rig.controller.displayChoices.map(\.connected) == [true, true, false])
        rig.controller.setPerDisplay(false)
        #expect(rig.controller.target == .shared)
    }

    @Test("R2.b: an overlay that stood in front of the menu bar shows its notice")
    func coveredNotice() async {
        let rig = StyleRig()
        rig.windows.inFront = [42]
        rig.controller.start()
        await rig.controller.pendingCheck?.value
        #expect(rows(rig).contains(.covered([2])))
    }
}

extension StyleColor {
    /// This colour with `alpha`.
    func withAlpha(_ alpha: Double) -> StyleColor {
        StyleColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}
