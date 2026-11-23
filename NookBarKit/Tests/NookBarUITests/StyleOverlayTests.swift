import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// The style's overlay window and what it draws (STYLE-01 to STYLE-04, STYLE-13; R1 to R3, R12 of slice 11), built
/// without being shown.
@MainActor
@Suite("Style overlay")
struct StyleOverlayTests {
    private func panel() -> StyleOverlayPanel {
        StyleOverlayPanel(level: 24, makeTicker: { FakeTicker() })
    }

    private func look(_ style: MenuBarStyle, barHeight: Double = 30, darkBar: Bool = true) -> OverlayLook {
        OverlayLook(style: style, barHeight: barHeight, darkBar: darkBar)
    }

    private func srgb(_ color: CGColor?) -> [Double] {
        guard let color, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let converted = color.converted(to: space, intent: .defaultIntent, options: nil)
        else { return [] }
        return (converted.components ?? []).map { (Double($0) * 1000).rounded() / 1000 }
    }

    /// `rect` to a thousandth of a point, as the path's arithmetic leaves it.
    private func rounded(_ rect: CGRect) -> CGRect {
        func round(_ value: CGFloat) -> CGFloat { (value * 1000).rounded() / 1000 }
        return CGRect(x: round(rect.minX), y: round(rect.minY), width: round(rect.width), height: round(rect.height))
    }

    @Test("R1.a, INV2: a borderless, non-activating panel at the given level that takes no click and never becomes key")
    func windowKind() {
        let panel = panel()
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.level.rawValue == 24)
        #expect(panel.styleMask.contains(.borderless))
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.stationary))
        #expect(panel.collectionBehavior.contains(.ignoresCycle))
        #expect(!panel.isOpaque)
        #expect(!panel.hasShadow)
    }

    @Test("R9: the overlay has no full-screen role, so a full-screen app's Space never shows it", .tags(.negative))
    func notInFullScreen() {
        let panel = panel()
        #expect(!panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.collectionBehavior.contains(.fullScreenNone))
    }

    @Test("R1.a: placing it sets the frame it reports")
    func place() {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        #expect(panel.frame == NSRect(x: 0, y: 1410, width: 2560, height: 30))
        #expect(panel.overlayFrame == ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
    }

    @Test("R3.a: a solid fill is its sRGB colour and alpha")
    func solid() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        panel.apply(
            look(MenuBarStyle(fill: .solid(StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6)))), animated: false)
        let drawn = try #require(panel.drawn)
        #expect(srgb(drawn.fillLayer?.backgroundColor) == [0.1, 0.1, 0.12, 0.6])
        #expect(drawn.gradientLayer == nil)
        #expect(drawn.effectView == nil)
    }

    @Test("R3.b: a gradient has exactly its two colours, left to right")
    func gradient() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        panel.apply(
            look(
                MenuBarStyle(
                    fill: .gradient(StyleColor(red: 1, green: 0, blue: 0), StyleColor(red: 0, green: 0, blue: 1)))),
            animated: false)
        let layer = try #require(panel.drawn?.gradientLayer)
        let colors = try #require(layer.colors as? [CGColor])
        #expect(colors.map(srgb) == [[1, 0, 0, 1], [0, 0, 1, 1]])
        #expect(layer.startPoint == CGPoint(x: 0, y: 0.5))
        #expect(layer.endPoint == CGPoint(x: 1, y: 0.5))
    }

    @Test("R3.c: a material fills the bar with the system's effect view, blended behind the window and always active")
    func material() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        panel.apply(look(MenuBarStyle(fill: .material(.menu))), animated: false)
        let effect = try #require(panel.drawn?.effectView)
        #expect(effect.material == .menu)
        #expect(effect.blendingMode == .behindWindow)
        #expect(effect.state == .active)
        #expect(effect.frame == NSRect(x: 0, y: 0, width: 2560, height: 30))
        let materials: [(StyleMaterial, NSVisualEffectView.Material)] = [
            (.sidebar, .sidebar), (.hud, .hudWindow), (.underWindow, .underWindowBackground),
        ]
        for (material, expected) in materials {
            panel.apply(look(MenuBarStyle(fill: .material(material))), animated: false)
            #expect(panel.drawn?.effectView?.material == expected)
        }
    }

    @Test("R3.d: radius 12 and a 2 pt border on a 30 pt bar; radius 20 is drawn as 15")
    func radiusAndBorder() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        panel.apply(look(MenuBarStyle(fill: .solid(.black), cornerRadius: 12, borderWidth: 2)), animated: false)
        let bar = try #require(panel.drawn?.barLayer)
        #expect(bar.cornerRadius == 12)
        #expect(bar.borderWidth == 2)
        #expect(bar.masksToBounds)
        panel.apply(look(MenuBarStyle(fill: .solid(.black), cornerRadius: 20)), animated: false)
        #expect(panel.drawn?.barLayer.cornerRadius == 15)
    }

    @Test("R3.f: with the shadow on, the bar sits at the top and the shadow, 0.35 deep, shows only in the 4 pt below")
    func shadow() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1406, width: 2560, height: 34))
        panel.apply(look(MenuBarStyle(fill: .solid(.black), shadow: true)), animated: false)
        let drawn = try #require(panel.drawn)
        #expect(drawn.barView.frame == NSRect(x: 0, y: 4, width: 2560, height: 30))
        let shadow = try #require(drawn.shadowLayer)
        #expect(shadow.shadowOpacity == 0.35)
        #expect(shadow.shadowRadius == 3)
        #expect(shadow.shadowOffset == CGSize(width: 0, height: -1))
        #expect(drawn.shadowHost.mask?.frame == CGRect(x: 0, y: 0, width: 2560, height: 4))
        #expect(panel.ignoresMouseEvents)
    }

    @Test("R3.f: with the shadow off there is no shadow layer", .tags(.negative))
    func noShadow() {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        panel.apply(look(MenuBarStyle(fill: .solid(.black))), animated: false)
        #expect(panel.drawn?.shadowLayer == nil)
    }

    @Test("R12.a: Liquid Glass, clear with a tint, drawn by the glass view with the bar's radius and no interaction")
    func glass() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1410, width: 2560, height: 30))
        let tint = StyleColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 0.5)
        panel.apply(look(MenuBarStyle(fill: .glass(.clear, tint: tint), cornerRadius: 20)), animated: false)
        let glass = try #require(panel.drawn?.glassView)
        #expect(glass.style == .clear)
        #expect(srgb(glass.tintColor?.cgColor) == [0.2, 0.4, 0.8, 0.5])
        #expect(glass.cornerRadius == 15)
        // `effectIsInteractive` is in the macOS 27 SDK only, whose AppKit is version 2775; CI builds with Xcode 26's macOS
        // 26 SDK, whose Swift is already 6.3, so the SDK's AppKit version decides and not the compiler's.
        #if canImport(AppKit, _version: 2700)
            if #available(macOS 27, *) {
                #expect(!glass.effectIsInteractive)
            }
        #endif
    }

    @Test("Q4: the overlay takes the bar's look, dark or light")
    func appearance() {
        let panel = panel()
        panel.apply(look(MenuBarStyle(fill: .material(.menu)), darkBar: true), animated: false)
        #expect(panel.appearance?.name == .darkAqua)
        panel.apply(look(MenuBarStyle(fill: .material(.menu)), darkBar: false), animated: false)
        #expect(panel.appearance?.name == .aqua)
    }

    @Test("R7: closing it orders it out for good")
    func close() {
        let panel = panel()
        panel.apply(look(MenuBarStyle(fill: .solid(.black))), animated: false)
        panel.close()
        #expect(!panel.isShown)
        #expect(!panel.isVisible)
    }

    @Test(
        "R4.a: pills show the fill only inside them, with the style's radius, at most half their height, border and shadow"
    )
    func pills() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1406, width: 2560, height: 34))
        let pills = [
            ScreenRect(x: 1998, y: 2, width: 28, height: 26), ScreenRect(x: 2028, y: 2, width: 44, height: 26),
            ScreenRect(x: 2078, y: 2, width: 26, height: 26),
        ]
        let style = MenuBarStyle(fill: .solid(.black), cornerRadius: 6, borderWidth: 1, shadow: true)
        panel.apply(OverlayLook(style: style, barHeight: 30, darkBar: true, pills: pills), animated: false)
        let drawn = try #require(panel.drawn)
        let mask = try #require(drawn.pillMask)
        #expect(drawn.barLayer.mask === mask)
        let path = try #require(mask.path)
        // The bar's own coordinates start at its bottom-left corner: 2 pt from its top is 2 pt from its bottom too.
        #expect(rounded(path.boundingBox) == CGRect(x: 1998, y: 2, width: 106, height: 26))
        #expect(path.contains(CGPoint(x: 2012, y: 15)))
        #expect(!path.contains(CGPoint(x: 2027, y: 15)))
        #expect(!path.contains(CGPoint(x: 1998.5, y: 2.5)))
        #expect(path.contains(CGPoint(x: 2001, y: 5)))
        #expect(drawn.barLayer.cornerRadius == 0 && drawn.barLayer.borderWidth == 0)
        let border = try #require(drawn.pillBorder)
        #expect(border.path == path)
        #expect(border.lineWidth == 2)
        #expect(srgb(border.strokeColor) == srgb(style.borderColor.cgColor))
        #expect(drawn.shadowLayer?.shadowPath == path)
        // Radius 20 on a 26 pt pill is drawn as 13: the corner at 3 pt in is cut off.
        var round = style
        round.cornerRadius = 20
        panel.apply(OverlayLook(style: round, barHeight: 30, darkBar: true, pills: pills), animated: false)
        let roundPath = try #require(panel.drawn?.pillMask?.path)
        #expect(!roundPath.contains(CGPoint(x: 2001, y: 5)))
        #expect(roundPath.contains(CGPoint(x: 2000, y: 15)))
    }

    @Test("R4.d: an empty list of pills draws nothing: no fill, border or shadow", .tags(.negative))
    func noPills() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1406, width: 2560, height: 34))
        let style = MenuBarStyle(fill: .solid(.black), borderWidth: 1, shadow: true)
        panel.apply(OverlayLook(style: style, barHeight: 30, darkBar: true, pills: []), animated: false)
        let drawn = try #require(panel.drawn)
        #expect(drawn.pillMask?.path?.isEmpty == true)
        #expect(drawn.pillBorder?.path?.isEmpty == true)
        #expect(drawn.shadowLayer?.shadowPath?.isEmpty == true)
    }

    @Test(
        "SPEC-002 R1.b, R2.b: notchBlackoutLayer spans full bar behind capsules, and evenOdd shadowCutoutMask preserves shadow below inset capsule"
    )
    func notchBlackoutAndEvenOddShadow() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 2560, y: 1040, width: 1512, height: 37))
        let capsule = ScreenRect(x: 6, y: 3, width: 1500, height: 27)
        let style = MenuBarStyle(
            fill: .solid(StyleColor(red: 0.2, green: 0.2, blue: 0.3, alpha: 0.8)),
            cornerRadius: 10, borderWidth: 1, shadow: true, horizontalInset: 6, verticalInset: 3, blackoutNotch: true)
        panel.apply(
            OverlayLook(style: style, barHeight: 33, darkBar: true, pills: [capsule], blackoutNotch: true),
            animated: false)
        let drawn = try #require(panel.drawn)
        let blackout = try #require(drawn.notchBlackoutLayer)
        #expect(blackout.frame == CGRect(x: 0, y: 4, width: 1512, height: 33))
        #expect(srgb(blackout.backgroundColor) == [0, 0, 0, 1])

        let cutout = try #require(drawn.shadowCutoutMask)
        #expect(cutout.fillRule == .evenOdd)
        let maskPath = try #require(cutout.path)
        // Inside the capsule (x: 100, y: 20 in bounds) is cut out; right below the inset capsule (x: 100, y: 5 in bounds, inside the 3 pt bottom inset!) is visible!
        #expect(!maskPath.contains(CGPoint(x: 100, y: 20), using: .evenOdd))
        #expect(maskPath.contains(CGPoint(x: 100, y: 5), using: .evenOdd))
    }

    @Test(
        "R2.b: Liquid Glass and Material split/inset capsules frame each capsule separately instead of spanning full bar"
    )
    func glassAndMaterialCapsulesFollowInsetsAndSplitBar() throws {
        let panel = panel()
        panel.place(ScreenRect(x: 0, y: 1410, width: 1512, height: 32))
        let left = ScreenRect(x: 12, y: 4, width: 280, height: 24)
        let right = ScreenRect(x: 1120, y: 4, width: 380, height: 24)
        let glassStyle = MenuBarStyle(
            fill: .glass(.regular, tint: StyleColor(red: 0.2, green: 0.3, blue: 0.8, alpha: 0.5)),
            cornerRadius: 10, borderWidth: 1, horizontalInset: 12, verticalInset: 4)
        panel.apply(
            OverlayLook(style: glassStyle, barHeight: 32, darkBar: true, pills: [left, right]), animated: false)
        let glassDrawn = try #require(panel.drawn)
        try #require(glassDrawn.capsuleGlassViews.count == 2)
        #expect(glassDrawn.capsuleGlassViews[0].frame == NSRect(x: 12, y: 4, width: 280, height: 24))
        #expect(glassDrawn.capsuleGlassViews[1].frame == NSRect(x: 1120, y: 4, width: 380, height: 24))
        #expect(glassDrawn.capsuleGlassViews[0].cornerRadius == 10)

        let materialStyle = MenuBarStyle(
            fill: .material(.hud), cornerRadius: 10, horizontalInset: 12, verticalInset: 4)
        panel.apply(OverlayLook(style: materialStyle, barHeight: 32, darkBar: true, pills: [left]), animated: false)
        let materialDrawn = try #require(panel.drawn)
        try #require(materialDrawn.capsuleEffectViews.count == 1)
        #expect(materialDrawn.capsuleEffectViews[0].frame == NSRect(x: 12, y: 4, width: 280, height: 24))
        #expect(materialDrawn.capsuleEffectViews[0].layer?.cornerRadius == 10)
    }
}
