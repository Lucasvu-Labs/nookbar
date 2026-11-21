import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// What the layout tells the log (DIAG-03, R9): counts, numbers and case names, never a key, a name or a bundle.
@Suite("Layout event log")
struct LayoutEventLogTests {
    @Test("a wait for Mission Control reads as whole milliseconds (R3.a of SPEC-FURL-2026-11-18-006)")
    func missionControlWait() {
        #expect(
            LayoutEvent.waitedForMissionControl(milliseconds: 2300).logLine
                == "Waited 2300 ms for Mission Control to close before reading the menu bar")
    }

    @Test(
        "a wait for a hidden main menu bar reads as whole milliseconds, and a run left with no reading says so (R1.a, R1.b of SPEC-FURL-2026-11-21-006)"
    )
    func menuBarWait() {
        #expect(
            LayoutEvent.waitedForMenuBar(milliseconds: 2900).logLine
                == "Waited 2900 ms for the main menu bar to show before reading it")
        #expect(
            LayoutEvent.unsettledUnread.logLine
                == "Layout marked unsettled: NookBar could not read the menu bar after its drags")
    }

    @Test("each event reads as counts and case names")
    func lines() {
        #expect(
            LayoutEvent.saved(LayoutCounts(visible: 3, hidden: 2, alwaysHidden: 1, unplaced: 0), created: true).logLine
                == "Created the layout: 3 visible, 2 hidden, 1 always hidden, 0 unplaced")
        #expect(
            LayoutEvent.planned(.placement, moves: 1, pass: 2).logLine
                == "Arranging (placement), pass 2: 1 move planned")
        #expect(
            LayoutEvent.finished(.settings, .failed(.blocked(.spotlight), drags: 2)).logLine
                == "Arranged (settings): failed: blocked spotlight after 2 drags")
        #expect(LayoutEvent.resumed(.matched).logLine == "Layout matches the saved one; recording resumes")
        #expect(
            LayoutEvent.notchCheck(under: 2, of: 9).logLine
                == "Notch check: 2 of 9 visible items do not fit right of a notch")
        #expect(
            LayoutEvent.notchNotMoving(1, .noAccessibility).logLine
                == "Notch check: not moving 1 items: no-accessibility")
        #expect(LayoutEvent.notchNotMoving(3, .unsettled).logLine == "Notch check: not moving 3 items: unsettled")
        #expect(LayoutEvent.notchNoIcon.logLine == "Notch check: no icon in the reading")
        #expect(
            LayoutEvent.droppedStart(.focusMode).logLine
                == "Dropped focus-mode before it started: it was turned off while it waited")
        #expect(
            LayoutEvent.droppedStart(.cleanSetup).logLine
                == "Dropped clean-setup before it started: it was turned off while it waited")
        #expect(
            LayoutEvent.finished(.notch, .done(drags: 1)).logLine == "Arranged (notch): done after 1 drag")
        #expect(LayoutEvent.unplaced(2).logLine == "New items recorded as unplaced: 2")
        #expect(
            LayoutEvent.accessibilityFrames([.icon: ScreenRect(x: 2003, y: 3, width: 24, height: 24)]).logLine
                .hasSuffix(
                    "hidden-extension not read; icon at 2003, 24 pt"))
    }

    @Test("no event names an item, an app or a bundle", .tags(.negative))
    func noNames() {
        let events: [LayoutEvent] = [
            .saved(LayoutCounts(visible: 1, hidden: 0, alwaysHidden: 0, unplaced: 1), created: false),
            .planned(.settings, moves: 2, pass: 1), .finished(.restore, .done(drags: 1)), .unsettled,
            .resumed(.kept), .resumed(.noLayout), .resumed(.restored), .resumed(.applied), .unplaced(1),
            .finished(.keep, .refused(.noLayout)),
        ]
        for line in events.map(\.logLine) {
            #expect(!line.contains("com."))
            #expect(!line.contains("/"))
            #expect(!line.isEmpty)
        }
    }
}
