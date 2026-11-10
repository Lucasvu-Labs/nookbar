import NookBarCore
import Testing

@Suite("Style contrast")
struct StyleContrastTests {
    private func ratio(_ state: ContrastState) -> Double? {
        if case .ratio(let value) = state { return (value * 10).rounded() / 10 }
        return nil
    }

    @Test("R5.a: white at alpha 0.5 over a backdrop of luminance 0.8, with white items: 1.1, and the warning shows")
    func translucentWhiteOnALightWallpaper() {
        let state = StyleContrast.check(
            fill: .solid(StyleColor(red: 1, green: 1, blue: 1, alpha: 0.5)), foregroundIsWhite: true, backdrop: 0.8,
            opaqueMaterials: false)
        #expect(ratio(state) == 1.1)
        #expect(state.warns)
    }

    @Test("R5.b: near-black at alpha 0.8 with no backdrop known, with white items: 17.4, no warning")
    func darkFill() {
        let state = StyleContrast.check(
            fill: .solid(StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.8)), foregroundIsWhite: true,
            backdrop: nil, opaqueMaterials: false)
        #expect(ratio(state) == 17.4)
        #expect(!state.warns)
    }

    @Test("R5.c: a material over a wallpaper that could not be read is unknown, with no warning")
    func materialUnknown() {
        let state = StyleContrast.check(
            fill: .material(.menu), foregroundIsWhite: true, backdrop: nil, opaqueMaterials: false)
        #expect(state == .unknown)
        #expect(!state.warns)
    }

    @Test("R5.d: a gradient from opaque black to white with black items counts its black end: 1.0, the warning shows")
    func gradientWorseEnd() {
        let state = StyleContrast.check(
            fill: .gradient(.black, .white), foregroundIsWhite: false, backdrop: nil, opaqueMaterials: false)
        #expect(ratio(state) == 1.0)
        #expect(state.warns)
    }

    @Test("R5.f: a fill at alpha 0.2 with no backdrop known is not judged", .tags(.negative))
    func tooTranslucent() {
        let state = StyleContrast.check(
            fill: .solid(StyleColor(red: 1, green: 1, blue: 1, alpha: 0.2)), foregroundIsWhite: true, backdrop: nil,
            opaqueMaterials: false)
        #expect(state == .unknown)
        #expect(!state.warns)
    }

    @Test("R5.g: no fill over a backdrop of luminance 0.9, with white items: 1.1, and the warning shows")
    func noFillOnALightWallpaper() {
        let state = StyleContrast.check(fill: .none, foregroundIsWhite: true, backdrop: 0.9, opaqueMaterials: false)
        #expect(ratio(state) == 1.1)
        #expect(state.warns)
        #expect(
            StyleContrast.check(fill: .none, foregroundIsWhite: true, backdrop: nil, opaqueMaterials: false)
                == .unknown)
    }

    @Test("R10: with Reduce Transparency, a material or glass is the bar's opaque grey: no warning on either bar")
    func opaqueMaterials() {
        for foregroundIsWhite in [true, false] {
            for fill in [StyleFill.material(.hud), .glass(.clear, tint: nil)] {
                let state = StyleContrast.check(
                    fill: fill, foregroundIsWhite: foregroundIsWhite, backdrop: nil, opaqueMaterials: true)
                #expect(!state.warns)
                #expect(state != .unknown)
            }
        }
        let dark = StyleContrast.check(
            fill: .material(.menu), foregroundIsWhite: true, backdrop: nil, opaqueMaterials: true)
        #expect(ratio(dark) == 13.1)
    }

    @Test("a material over a known backdrop takes the backdrop: luminance 0.8 behind white items warns")
    func materialOverKnownBackdrop() {
        let state = StyleContrast.check(
            fill: .material(.sidebar), foregroundIsWhite: true, backdrop: 0.8, opaqueMaterials: false)
        #expect(state.warns)
    }
}
