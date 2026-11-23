import Foundation
import NookBarCore
import Testing

@Suite("Style settings")
struct StyleSettingsTests {
    private let studio = unwrapped(DisplayKey(uuid: "37D8832A-2D66-4A47-9B5A-7F0C2B5E8E01"))
    private let builtIn = unwrapped(DisplayKey(uuid: "39EC9B15-6C3B-4F8E-A2D4-1B9E0C7D5A22"))
    private let red = MenuBarStyle(fill: .solid(StyleColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 0.9)))
    private let gradient = MenuBarStyle(
        fill: .gradient(StyleColor(red: 0, green: 0, blue: 0), StyleColor(red: 1, green: 1, blue: 1)))
    private let shared = MenuBarStyle(fill: .material(.sidebar), borderWidth: 1)

    private func perDisplay() -> StyleSettings {
        var settings = StyleSettings(shared: shared, perDisplay: true)
        settings.set(red, for: studio, name: "Studio Display")
        settings.set(gradient, for: builtIn, name: "Built-in Retina Display")
        return settings
    }

    @Test("R4.a: each display keeps its own style by its UUID, whatever number macOS gives it after a restart")
    func stylesByUUID() throws {
        let settings = perDisplay()
        let read = try JSONDecoder().decode(StyleSettings.self, from: JSONEncoder().encode(settings))
        #expect(read == settings)
        #expect(read.style(for: DisplayKey(uuid: "37d8832a-2d66-4a47-9b5a-7f0c2b5e8e01")) == red)
        #expect(read.style(for: builtIn) == gradient)
    }

    @Test("R4.b: with styles per display off, every display paints the shared style")
    func perDisplayOff() {
        var settings = perDisplay()
        settings.perDisplay = false
        #expect(settings.style(for: studio) == shared)
        #expect(settings.style(for: builtIn) == shared)
        #expect(settings.style(for: nil) == shared)
    }

    @Test("R4.c: a display plugged in again finds its saved style")
    func pluggedInAgain() {
        let settings = perDisplay()
        // Nothing is removed while the display is away: the lookup by its UUID finds the entry again.
        #expect(settings.displays.map(\.display) == [builtIn, studio])
        #expect(settings.style(for: studio) == red)
    }

    @Test("R4.d: a display never seen gets the shared style, and looking it up writes nothing", .tags(.negative))
    func newDisplay() {
        let settings = perDisplay()
        let stranger = DisplayKey(uuid: "0F0F0F0F-0000-4000-8000-000000000001")!
        #expect(settings.style(for: stranger) == shared)
        #expect(settings.displays.count == 2)
    }

    @Test("R4.e: two displays with the same name stay apart by their UUIDs", .tags(.negative))
    func sameNames() {
        var settings = StyleSettings(shared: shared, perDisplay: true)
        settings.set(red, for: studio, name: "LG HDR 4K")
        settings.set(gradient, for: builtIn, name: "LG HDR 4K")
        #expect(settings.style(for: studio) == red)
        #expect(settings.style(for: builtIn) == gradient)
    }

    @Test("Q7: at most 16 displays, the one edited last first; editing again moves an entry to the front")
    func mostRecentlyEditedFirst() {
        var settings = StyleSettings(perDisplay: true)
        let keys = (1...17).map { DisplayKey(uuid: String(format: "00000000-0000-4000-8000-%012d", $0))! }
        for key in keys {
            settings.set(red, for: key, name: nil)
        }
        #expect(settings.displays.count == 16)
        #expect(settings.displays.first?.display == keys[16])
        #expect(!settings.displays.contains { $0.display == keys[0] })
        settings.set(gradient, for: keys[5], name: nil)
        #expect(settings.displays.first?.display == keys[5])
        #expect(settings.displays.count == 16)
    }

    @Test("R7.b, Q6: Use the macOS Look resets the shared style and turns styles per display off, keeping them")
    func macOSLook() {
        var settings = perDisplay()
        settings.useMacOSLook()
        #expect(settings.shared == .macOSLook)
        #expect(!settings.perDisplay)
        #expect(!settings.isOn)
        #expect(settings.ownStyle(for: studio) == red)
    }

    @Test("R4, R5: Pills and Measure the Menu Bar start off and are written back as set")
    func pillsAndMeasure() throws {
        #expect(!StyleSettings().pills && !StyleSettings().measureMenuBar)
        #expect(!NookBarSettings.defaults.appearance.pills && !NookBarSettings.defaults.appearance.measureMenuBar)
        let settings = StyleSettings(shared: shared, pills: true, measureMenuBar: true)
        let read = try JSONDecoder().decode(StyleSettings.self, from: JSONEncoder().encode(settings))
        #expect(read.pills && read.measureMenuBar)
        #expect(read.otherFields.isEmpty)
    }

    @Test(
        "R4.f: a hand-edited appearance reads safely: a bad entry drops alone and fields it does not know stay",
        .tags(.negative))
    func handEdited() throws {
        let json = #"""
            {"style": {"fill": {"kind": "solid", "color": {"red": 1, "green": 1, "blue": 1, "alpha": 0.5}}},
             "perDisplay": "yes",
             "displays": [{"display": "not-a-uuid", "style": {}},
                          {"display": "37D8832A-2D66-4A47-9B5A-7F0C2B5E8E01", "name": "Studio Display",
                           "style": {"shadow": true}, "pinned": 1}],
             "pills": true, "glow": 2}
            """#
        let settings = try JSONDecoder().decode(StyleSettings.self, from: Data(json.utf8))
        #expect(settings.shared.fill == .solid(StyleColor(red: 1, green: 1, blue: 1, alpha: 0.5)))
        #expect(!settings.perDisplay)
        #expect(settings.displays.map(\.display) == [studio])
        #expect(settings.displays.first?.style == MenuBarStyle(shadow: true))
        // Slice 14 knows `pills` (R4); a field it does not know still stays (R4.f).
        #expect(settings.pills)
        #expect(!settings.measureMenuBar)
        #expect(settings.otherFields["glow"] == .integer(2))
        let written = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        #expect(written["pills"] as? Bool == true)
        #expect(written["glow"] as? Int == 2)
        let entry = try #require((written["displays"] as? [[String: Any]])?.first)
        #expect(entry["pinned"] as? Int == 1)
        #expect(entry["name"] as? String == "Studio Display")
    }

    @Test(
        "SPEC-002 R1.a, R3.a, U2: layoutMode syncs two-way with pills, encodes kebab-case, and useMacOSLook resets layoutMode"
    )
    func layoutModeAndMayPaint() throws {
        let legacyJSON = #"{"pills": true}"#
        var decoded = try JSONDecoder().decode(StyleSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.layoutMode == .pills)
        #expect(decoded.pills)
        decoded.pills = false
        #expect(decoded.layoutMode == .fullBar)
        decoded.layoutMode = .splitBar
        #expect(!decoded.pills)
        // Setting pills = false while in splitBar keeps splitBar (U2).
        decoded.pills = false
        #expect(decoded.layoutMode == .splitBar)
        let encoded = try JSONEncoder().encode(decoded)
        let obj = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(obj["layoutMode"] as? String == "split-bar")
        #expect(obj["pills"] as? Bool == false)
        let roundTrip = try JSONDecoder().decode(StyleSettings.self, from: encoded)
        #expect(roundTrip.layoutMode == .splitBar)
        decoded.useMacOSLook()
        #expect(decoded.layoutMode == .fullBar)

        let notchOnly = StyleSettings(shared: MenuBarStyle(blackoutNotch: true))
        let externalMetric = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410), key: studio)
        let notchedMetric = DisplayMetrics(
            frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
            visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32,
            auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 1045, width: 663.5, height: 32),
            auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 1045, width: 663.5, height: 32), key: builtIn)
        #expect(notchOnly.mayPaint)
        #expect(!notchOnly.isOn(displays: [externalMetric]))
        #expect(notchOnly.isOn(displays: [externalMetric, notchedMetric]))
    }
}
