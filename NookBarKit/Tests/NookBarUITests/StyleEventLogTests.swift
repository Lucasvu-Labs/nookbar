import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The style's log lines hold counts, case names and a display's place, never its name or UUID, a colour or a path
/// (DIAG-03; INV5 of slice 11).
@MainActor
@Suite("Style event log")
struct StyleEventLogTests {
    @Test("INV5: every line of a busy session names no display, UUID or colour", .tags(.negative))
    func noPersonalData() {
        var settings = StyleFixture.settings()
        settings.appearance.perDisplay = true
        settings.appearance.set(
            MenuBarStyle(fill: .solid(StyleColor(red: 0.731, green: 0.2, blue: 0.3))), for: StyleFixture.builtInKey,
            name: "Built-in Retina Display")
        let rig = StyleRig(settings)
        rig.windows.inFront = [42]
        rig.controller.start()
        rig.windows.bars = [StyleFixture.externalBar]
        rig.controller.rebuild(.space)
        rig.windows.readable = false
        rig.controller.rebuild(.appActivated)
        rig.displays = [StyleFixture.external]
        rig.windows.readable = true
        rig.controller.rebuild(.displays)
        rig.controller.stop()
        let lines = rig.events.map(\.logLine)
        #expect(lines.count >= 6)
        for line in lines {
            for secret in ["Studio", "Built-in", "37D8832A", "39EC9B15", "0.731", "0.1"] {
                #expect(!line.contains(secret), "\(line)")
            }
        }
    }

    @Test("the lines read as the spec gives them")
    func lines() {
        #expect(
            StyleEvent.started(on: false, overlays: 0, nookBarWindows: 0).logLine
                == "Style: off, 0 overlays, 0 NookBar windows at the menu level")
        #expect(StyleEvent.overlays(2, of: 2, cause: .launch).logLine == "Style overlays: 2 of 2 displays (launch)")
        #expect(
            StyleEvent.order(behind: 1, of: 1).logLine == "Style overlay order: behind the menu bar on 1 of 1 displays")
        #expect(
            StyleEvent.covered(display: 1, of: 2).logLine
                == "Style overlay covered the menu bar on display 1 of 2; hidden")
        #expect(StyleEvent.pills(3, displays: 1).logLine == "Style pills: 3 on 1 displays")
        #expect(
            StyleEvent.measured(display: 1, of: 2, known: true).logLine
                == "Style contrast: measured the menu bar on display 1 of 2")
        #expect(
            StyleEvent.measured(display: 2, of: 2, known: false).logLine
                == "Style contrast: no picture of the menu bar on display 2 of 2")
    }
}
