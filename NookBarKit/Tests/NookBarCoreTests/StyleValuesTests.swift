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
        #expect(StylePreset.warmSunset.style.fill.kind == .gradient)
    }

    @Test(
        "SPEC-NOOKBAR-2026-11-26-001 R1.a, R1.b: studioCobalt replaces liquidIndigo, and no preset colour or default second colour is purple",
        .tags(.negative))
    func studioCobaltAndAmberPalette() throws {
        let rawNames = StylePreset.allCases.map(\.rawValue)
        #expect(
            rawNames == [
                "macOSLook", "studioCobalt", "obsidianSplit", "frostedPills", "notchStealth", "warmSunset",
            ])
        #expect(!rawNames.contains("liquidIndigo"))

        let cobalt = try #require(StylePreset(rawValue: "studioCobalt"))
        #expect(cobalt.layoutMode == .fullBar)
        // No colour a preset or the gradient picker brings is indigo or purple: hue 225° to 330°, clearly saturated.
        func isPurple(_ color: StyleColor) -> Bool {
            let high = max(color.red, color.green, color.blue)
            let low = min(color.red, color.green, color.blue)
            // A near-black or greyish colour, such as Obsidian's, has no hue the eye reads.
            guard high > 0.2, (high - low) / high > 0.35 else { return false }
            let delta = high - low
            var hue: Double
            if high == color.red {
                hue = 60 * ((color.green - color.blue) / delta).truncatingRemainder(dividingBy: 6)
            } else if high == color.green {
                hue = 60 * ((color.blue - color.red) / delta + 2)
            } else {
                hue = 60 * ((color.red - color.green) / delta + 4)
            }
            if hue < 0 { hue += 360 }
            return (225...330).contains(hue)
        }
        var colors = [StyleFill.defaultSecondColor]
        for preset in StylePreset.allCases {
            switch preset.style.fill {
            case .solid(let color): colors.append(color)
            case .gradient(let left, let right): colors += [left, right]
            case .glass(_, let tint?): colors.append(tint)
            case .none, .material, .glass(_, .none): break
            }
        }
        #expect(colors.count >= 5)
        #expect(colors.allSatisfy { !isPurple($0) })
        #expect(isPurple(StyleColor(red: 0.28, green: 0.30, blue: 0.68)))
        // The presets' colours are checked by what they do, below (R9, R11 of SPEC-FURL-2026-11-28-001).
    }

    /// The asset catalog's AccentColor, light and dark, as sRGB colours.
    private static func accentVariants() throws -> [StyleColor] {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // NookBarCoreTests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // NookBarKit
            .deletingLastPathComponent()  // app
            .appending(path: "NookBar/Assets.xcassets/AccentColor.colorset/Contents.json")
        struct Asset: Decodable {
            struct Entry: Decodable {
                struct Color: Decodable {
                    var components: [String: String]
                }
                var color: Color
            }
            var colors: [Entry]
        }
        func channel(_ text: String?) -> Double {
            guard let text else { return 0 }
            if text.hasPrefix("0x"), let value = Int(text.dropFirst(2), radix: 16) { return Double(value) / 255 }
            return Double(text) ?? 0
        }
        let asset = try JSONDecoder().decode(Asset.self, from: Data(contentsOf: file))
        return asset.colors.map { entry in
            let parts = entry.color.components
            return StyleColor(
                red: channel(parts["red"]), green: channel(parts["green"]), blue: channel(parts["blue"]),
                alpha: channel(parts["alpha"]))
        }
    }

    @Test("R11 of SPEC-FURL-2026-11-28-001: white text on NookBar's accent, light and dark, reads at 4.5:1 or more")
    func accentVariantsCarryWhiteText() throws {
        let variants = try Self.accentVariants()
        #expect(variants.count == 2)
        for variant in variants {
            #expect(variant.contrast(with: .white) >= 4.5, "accent \(variant)")
        }
    }

    @Test(
        "STYLE-06: a glass fill's tint counts in the contrast check, so white tinted glass under white items warns",
        .tags(.negative))
    func glassTintCountsInTheContrastCheck() {
        let whiteGlass = StyleFill.glass(.regular, tint: StyleColor(red: 1, green: 1, blue: 1, alpha: 0.6))
        let state = StyleContrast.check(
            fill: whiteGlass, foregroundIsWhite: true, backdrop: 0.05, opaqueMaterials: false)
        #expect(state.warns)
        // Untinted glass still shows the wallpaper itself.
        #expect(
            StyleContrast.check(
                fill: .glass(.regular, tint: nil), foregroundIsWhite: true, backdrop: 0.05, opaqueMaterials: false)
                == .ratio(StyleColor.gray(luminance: 0.05).contrast(with: .white)))
    }

    @Test(
        "R11 of SPEC-FURL-2026-11-28-001: a preset with a colour of its own keeps white items at 3:1 or more, over any wallpaper for a solid or gradient fill and over a dark one for tinted glass"
    )
    func presetsKeepWhiteItemsReadable() {
        for preset in StylePreset.allCases {
            let fill = preset.style.fill
            let wallpapers: [Double]
            switch fill {
            case .solid, .gradient: wallpapers = [0, 0.5, 0.8, 1]
            case .glass(_, .some): wallpapers = [0, 0.05, 0.2]
            case .none, .material, .glass(_, .none): wallpapers = []
            }
            for wallpaper in wallpapers {
                let state = StyleContrast.check(
                    fill: fill, foregroundIsWhite: true, backdrop: wallpaper, opaqueMaterials: false)
                #expect(!state.warns, "\(preset.rawValue) over \(wallpaper): \(state)")
            }
        }
    }

    @Test(
        "R11 of SPEC-FURL-2026-11-28-001: on each preset's own colours the secondary bar's small text reads at 4.5:1 over black and white alike"
    )
    func secondaryBarTextReadsOnEveryPresetColour() {
        for preset in StylePreset.allCases {
            let colors: [StyleColor]
            let least: Double
            switch preset.style.fill {
            case .solid(let color): (colors, least) = ([color], 0.72)
            case .gradient(let left, let right): (colors, least) = ([left, right], 0.72)
            case .glass(_, let tint?): (colors, least) = ([tint], 0.55)
            case .none, .material, .glass(_, .none): continue
            }
            let readable = StyleContrast.readable(colors, minimumAlpha: least)
            let text: StyleColor = readable.textIsWhite ? .white : .black
            for color in readable.colors {
                #expect(color.alpha >= least)
                for backdrop in [StyleColor.black, .white] {
                    #expect(
                        color.composited(over: backdrop).contrast(with: text) >= 4.5,
                        "\(preset.rawValue) over \(backdrop)")
                }
            }
        }
        // Studio Cobalt's blue is dark enough for white text once nearly opaque; a light tint takes black text.
        let cobalt = StyleContrast.readable(
            [StyleColor(red: 0, green: 0.443, blue: 0.890, alpha: 0.38)], minimumAlpha: 0.55)
        #expect(cobalt.textIsWhite)
        let light = StyleContrast.readable([StyleColor(red: 1, green: 1, blue: 1, alpha: 0.6)], minimumAlpha: 0.55)
        #expect(!light.textIsWhite)
    }
}
