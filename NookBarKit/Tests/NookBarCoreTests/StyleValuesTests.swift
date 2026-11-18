import Foundation
import NookBarCore
import Testing

@Suite("Style values")
struct StyleValuesTests {
    private func decode<Value: Decodable>(_ type: Value.Type, _ json: String) throws -> Value {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    @Test("R3.d: radius 12 and a 2 pt border on a 30 pt bar stay; radius 20 is drawn as 15")
    func radiusOnABar() {
        let style = MenuBarStyle(fill: .solid(.black), cornerRadius: 12, borderWidth: 2)
        #expect(style.cornerRadius(forBarHeight: 30) == 12)
        #expect(style.borderWidth == 2)
        #expect(MenuBarStyle(fill: .solid(.black), cornerRadius: 20).cornerRadius(forBarHeight: 30) == 15)
    }

    @Test("R3.e: radius 25, border 9, a channel of 3.0 and one of -1 read clamped", .tags(.negative))
    func fileValuesAreClamped() throws {
        let style = try decode(
            MenuBarStyle.self,
            #"{"fill": {"kind": "solid", "color": {"red": 3.0, "green": -1, "blue": 0.5, "alpha": 0.6}}, "#
                + #""cornerRadius": 25, "borderWidth": 9, "shadow": true}"#)
        #expect(style.cornerRadius == 20)
        #expect(style.borderWidth == 3)
        #expect(style.fill == .solid(StyleColor(red: 1, green: 0, blue: 0.5, alpha: 0.6)))
        #expect(style.shadow)
    }

    @Test(
        "R3.e: a radius of 1e999 and a channel given as \"NaN\" read as 0, and the style still loads", .tags(.negative))
    func valuesThatAreNotFiniteNumbers() throws {
        let style = try decode(
            MenuBarStyle.self,
            #"{"fill": {"kind": "solid", "color": {"red": "NaN", "green": 0.2, "blue": 0.3, "alpha": "NaN"}}, "#
                + #""cornerRadius": 1e999, "borderWidth": 2}"#)
        #expect(style.cornerRadius == 0)
        #expect(style.borderWidth == 2)
        #expect(style.fill == .solid(StyleColor(red: 0, green: 0.2, blue: 0.3, alpha: 1)))
    }

    @Test(
        "R3.e: a colour or a style made in code with numbers that are not finite is clamped the same way",
        .tags(.negative))
    func codeValuesAreClamped() {
        let color = StyleColor(red: .nan, green: .infinity, blue: -.infinity, alpha: .nan)
        #expect(color == StyleColor(red: 0, green: 0, blue: 0, alpha: 1))
        var style = MenuBarStyle(cornerRadius: .nan, borderWidth: .infinity)
        #expect(style.cornerRadius == 0)
        #expect(style.borderWidth == 0)
        style.cornerRadius = 30
        style.borderWidth = -2
        #expect(style.cornerRadius == 20)
        #expect(style.borderWidth == 0)
    }

    @Test("each fill is written and read back, and an unknown kind reads as none")
    func fillsRoundTrip() throws {
        let fills: [StyleFill] = [
            .none, .solid(StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6)),
            .gradient(StyleColor(red: 1, green: 0, blue: 0), StyleColor(red: 0, green: 0, blue: 1, alpha: 0.5)),
            .material(.underWindow), .glass(.clear, tint: StyleColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 0.5)),
            .glass(.regular, tint: nil),
        ]
        for fill in fills {
            let data = try JSONEncoder().encode(fill)
            #expect(try JSONDecoder().decode(StyleFill.self, from: data) == fill)
        }
        #expect(try decode(StyleFill.self, #"{"kind": "plaid"}"#) == StyleFill.none)
        #expect(try decode(StyleFill.self, #"{"kind": "material", "material": "velvet"}"#) == .material(.menu))
    }

    @Test("the gradient's colours are written left then right, as an array of red, green, blue and alpha")
    func gradientShape() throws {
        let fill = StyleFill.gradient(StyleColor(red: 1, green: 0, blue: 0), StyleColor(red: 0, green: 0, blue: 1))
        let object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(fill)) as? [String: Any])
        #expect(object["kind"] as? String == "gradient")
        let colors = try #require(object["colors"] as? [[String: Double]])
        #expect(
            colors == [["red": 1, "green": 0, "blue": 0, "alpha": 1], ["red": 0, "green": 0, "blue": 1, "alpha": 1]])
    }

    @Test("R7: Apple's look paints nothing; a fill, a border or a shadow paints, the radius alone does not")
    func whatPaints() {
        #expect(!MenuBarStyle.macOSLook.isActive)
        #expect(!MenuBarStyle(cornerRadius: 12).isActive)
        #expect(MenuBarStyle(fill: .material(.menu)).isActive)
        #expect(MenuBarStyle(borderWidth: 1).isActive)
        #expect(MenuBarStyle(shadow: true).isActive)
    }

    @Test("WCAG: white on black is 21, the luminance of mid grey 0.5 is 0.214")
    func luminance() {
        #expect(abs(StyleColor.white.contrast(with: .black) - 21) < 0.001)
        #expect(abs(StyleColor(red: 0.5, green: 0.5, blue: 0.5).luminance - 0.214) < 0.001)
        #expect(abs(StyleColor.gray(luminance: 0.8).luminance - 0.8) < 0.000_1)
    }

    @Test(
        "SPEC-002 R1.a, R1.c: insets clamp into 0...16 and 0...6 (NaN/Inf -> 0), blackoutNotch paints only on a notched display, and presets expose distinct looks",
        .tags(.negative))
    func insetsBlackoutAndPresets() throws {
        var style = MenuBarStyle(horizontalInset: 24, verticalInset: -3, blackoutNotch: true)
        #expect(style.horizontalInset == 16)
        #expect(style.verticalInset == 0)
        #expect(style.blackoutNotch)
        #expect(!style.isActive)
        #expect(!style.paints(hasNotch: false))
        #expect(style.paints(hasNotch: true))
        style.horizontalInset = .nan
        style.verticalInset = .infinity
        #expect(style.horizontalInset == 0)
        #expect(style.verticalInset == 0)
        style.horizontalInset = 8
        style.verticalInset = 4
        let roundTripped = try JSONDecoder().decode(MenuBarStyle.self, from: JSONEncoder().encode(style))
        #expect(roundTripped == style)
        let bad = try decode(
            MenuBarStyle.self,
            #"{"horizontalInset": 99, "verticalInset": "NaN", "blackoutNotch": true}"#)
        #expect(bad.horizontalInset == 16)
        #expect(bad.verticalInset == 0)
        #expect(bad.blackoutNotch)
        #expect(StylePreset.macOSLook.style == .macOSLook)
        #expect(StylePreset.obsidianSplit.layoutMode == .splitBar)
        #expect(StylePreset.frostedPills.layoutMode == .pills)
        #expect(StylePreset.notchStealth.style.blackoutNotch)
        #expect(StylePreset.liquidIndigo.style.isActive)
        #expect(StylePreset.warmSunset.style.fill.kind == .gradient)
    }
}
