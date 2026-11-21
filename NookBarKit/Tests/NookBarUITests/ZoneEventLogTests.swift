import NookBarCore
import Testing

@testable import NookBarUI

/// What the zones write to the log (DIAG-03, R1, R3, R7, R8, R9): case names and numbers only, in the words `make smoke`
/// looks for.
@Suite("Zone log lines")
struct ZoneEventLogTests {
    @Test("R4.a of SPEC-FURL-2026-11-19-003: a change names the display NookBar's windows are on after smoke's words")
    func changeNamesTheWindowsDisplay() {
        let line = ZoneEvent.changed(
            .collapsed, cause: .relength, lengths: .even(637, width: 1512), width: 1512,
            windows: DisplayPosition(index: 2, count: 2)
        ).logLine
        #expect(
            line
                == "Zones: hidden collapsed, always hidden collapsed (relength); collapsed length 637 pt on a 1512 pt main display; items on display 2 of 2"
        )
        #expect(line.contains("collapsed length 637 pt on a 1512 pt main display"))
    }

    @Test("R5.a of SPEC-FURL-2026-11-20-001: an uneven pair's change names both lengths and the windows' display")
    func unevenChangeNamesBothLengths() {
        let pair = CollapsedPair(dividerLength: 1080, extensionLength: 637, narrowestWidth: 1512, widestWidth: 2560)
        #expect(
            ZoneEvent.changed(
                .collapsed, cause: .click, lengths: pair, width: 2560, windows: DisplayPosition(index: 1, count: 2)
            ).logLine
                == "Zones: hidden collapsed, always hidden collapsed (click); collapsed lengths: divider 1080 pt, extension 637 pt, for displays 1512 to 2560 pt wide; windows on a 2560 pt display; items on display 1 of 2"
        )
    }

    @Test("R7.a of SPEC-FURL-2026-11-20-003: the room line names the display, the answer and what it rests on")
    func roomLines() {
        #expect(
            ZoneEvent.room(hold: false, display: DisplayPosition(index: 2, count: 2), basis: .notch).logLine
                == "Room: display 2 of 2 has no room for Visible and Hidden (notch, no reading)")
        #expect(
            ZoneEvent.room(hold: true, display: DisplayPosition(index: 1, count: 2), basis: .noNotch).logLine
                == "Room: display 1 of 2 has room for Visible and Hidden (no notch, no reading)")
        #expect(
            ZoneEvent.room(hold: true, display: nil, basis: .reading).logLine
                == "Room: the display in use has room for Visible and Hidden (reading)")
        #expect(
            ZoneEvent.changed(.collapsed, cause: .room, lengths: .even(1080, width: 2560), width: 2560).logLine
                == "Zones: hidden collapsed, always hidden collapsed (room); collapsed length 1080 pt on a 2560 pt main display"
        )
    }

    @Test("R2.a, R2.f of SPEC-FURL-2026-11-20-001: a set-aside divider's collapse says so, never dropped")
    func setAsideCollapseLines() {
        let outOfView = ZoneEvent.collapsed(
            rightAgainstIcon: false, leftOutOfView: true, length: 637, setAside: .hiddenDivider
        ).logLine
        #expect(
            outOfView
                == "Collapsed: the hidden pair's hidden-divider is set aside on a display narrower than the widest; its other item (637 pt) is out of view"
        )
        #expect(!outOfView.contains("dropped") && !outOfView.contains("still drawn"))
        #expect(
            ZoneEvent.collapsed(rightAgainstIcon: true, leftOutOfView: false, length: 637, setAside: .hiddenDivider)
                .logLine
                == "Collapsed: the hidden pair's hidden-divider is set aside on a display narrower than the widest; its other item (637 pt) is still drawn"
        )
    }

    @Test("R3.a of SPEC-FURL-2026-11-21-009: an unjudged collapse on a narrower bar says the whole pair is set aside")
    func pairSetAsideLine() {
        #expect(
            ZoneEvent.pairSetAside.logLine
                == "Collapsed: the hidden pair is set aside on a display narrower than the widest; the items on its left may show there"
        )
    }

    @Test(
        "R4.b of SPEC-FURL-2026-11-19-003: with the windows' display unknown, the line reads as before",
        .tags(.negative))
    func changeWithoutTheWindowsDisplay() {
        #expect(
            ZoneEvent.changed(.collapsed, cause: .recovered, lengths: .even(1080, width: 2560), width: 2560).logLine
                == "Zones: hidden collapsed, always hidden collapsed (recovered); collapsed length 1080 pt on a 2560 pt main display"
        )
    }

    @Test("the placed items, a change, a collapse's outcome, a restore and an unclean start read as smoke expects them")
    func lines() {
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        #expect(
            ZoneEvent.placed(ControlItem.allCases, xs: [1922, 1939, 1955, 1972, 1988]).logLine
                == "Placed NookBar's 5 items: always-hidden-divider at 1922, always-hidden-extension at 1939, hidden-divider at 1955, hidden-extension at 1972, icon at 1988"
        )
        #expect(
            ZoneEvent.changed(hiddenShown, cause: .click, lengths: .even(1080, width: 2560), width: 2560).logLine
                == "Zones: hidden shown, always hidden collapsed (click); collapsed length 1080 pt on a 2560 pt main display"
        )
        #expect(
            ZoneEvent.changed(
                hiddenShown, cause: .click, lengths: .even(1080, width: 2560), width: 2560,
                display: DisplayPosition(index: 2, count: 2)
            ).logLine
                == "Zones: hidden shown, always hidden collapsed (click) from display 2 of 2; collapsed length 1080 pt on a 2560 pt main display"
        )
        #expect(
            ZoneEvent.changed(.collapsed, cause: .display, lengths: .even(637, width: 1512), width: 1512).logLine
                == "Zones: hidden collapsed, always hidden collapsed (display); collapsed length 637 pt on a 1512 pt main display"
        )
        #expect(
            ZoneEvent.collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 1080).logLine
                == "Collapsed: the hidden pair's right item is against the icon at 1080 pt; its left item is out of view"
        )
        #expect(
            ZoneEvent.collapsed(rightAgainstIcon: false, leftOutOfView: false, length: 972).logLine
                == "Collapsed: the hidden pair's right item is not against the icon at 972 pt; its left item is still drawn"
        )
        #expect(
            ZoneEvent.restored(.collapsed).logLine
                == "Restored the zones as saved: hidden collapsed, always hidden collapsed")
        #expect(
            ZoneEvent.keptShownAfterUncleanSession.logLine
                == "Kept every zone shown: the previous session ended abnormally; the layout is marked unsettled")
    }

    @Test("drops, problems, the icon's room and a slow placement name only cases and numbers")
    func problems() {
        #expect(
            ZoneEvent.dropped(.hiddenExtension, next: 972).logLine
                == "macOS dropped NookBar's hidden-extension; collapsing with 972 pt from now")
        #expect(
            ZoneEvent.dropped(.hiddenDivider, next: nil).logLine
                == "macOS dropped NookBar's hidden-divider after every lowering; every zone is shown")
        #expect(
            ZoneEvent.problem(.outOfOrder).logLine == "Every zone is shown: NookBar's items are out of order")
        #expect(
            ZoneEvent.problem(.missing(.icon)).logLine == "Every zone is shown: NookBar's icon is turned off")
        #expect(
            ZoneEvent.problem(.lengthsExhausted).logLine
                == "Every zone is shown: macOS keeps dropping the dividers on this display")
        #expect(
            ZoneEvent.problem(.notPlaced).logLine
                == "Every zone is shown: AppKit has not placed all of NookBar's items")
        #expect(ZoneEvent.iconWithoutRoom(true).logLine == "The menu bar has no room for NookBar's icon")
        #expect(ZoneEvent.iconWithoutRoom(false).logLine == "NookBar's icon has room again")
        #expect(
            ZoneEvent.iconWithoutRoom(false, x: 1810, displayWidth: 1512).logLine == "NookBar's icon has room again")
        #expect(
            ZoneEvent.placingTimedOut(.hiddenDivider).logLine
                == "AppKit had not placed NookBar's hidden-divider 1 s after it was made")
    }

    /// The no-room line says where the icon's window is, so that an owner check with two displays can tell whether the
    /// window went to a display whose menu bar has no room (SPEC-FURL-2026-11-13-004 R4).
    @Test("no room names the icon window's x and the width of its display, in numbers only (R4.a, R4.b)")
    func noRoomNamesTheDisplay() {
        #expect(
            ZoneEvent.iconWithoutRoom(true, x: 1810, displayWidth: 1512).logLine
                == "The menu bar has no room for NookBar's icon: its window is at x 1810 on a 1512 pt display")
        #expect(
            ZoneEvent.iconWithoutRoom(true, x: -712.5, displayWidth: 1512).logLine
                == "The menu bar has no room for NookBar's icon: its window is at x -712 on a 1512 pt display")
        #expect(
            ZoneEvent.iconWithoutRoom(true, x: 1810).logLine
                == "The menu bar has no room for NookBar's icon: its window is at x 1810 on no display")
    }

    @Test("items found out of order are written with each one's x, width and whether it is drawn, turned off or made")
    func seen() {
        let frames: [ControlItem: ControlFrame] = [
            .alwaysHiddenDivider: ControlFrame(frame: ScreenRect(x: 1946, y: 1440, width: 1, height: 24)),
            .alwaysHiddenExtension: ControlFrame(
                frame: ScreenRect(x: 1930, y: 1440, width: 16, height: 24), drawn: false),
            .hiddenDivider: ControlFrame(frame: ScreenRect(x: 1987.5, y: 1440, width: 9, height: 24)),
            .hiddenExtension: ControlFrame(frame: ScreenRect(x: 1963, y: 1440, width: 16, height: 24), visible: false),
        ]
        #expect(
            ZoneEvent.seen(frames).logLine
                == "AppKit shows NookBar's items: always-hidden-divider at 1946, 1 pt, drawn; always-hidden-extension at 1930, 16 pt, not drawn; hidden-divider at 1987, 9 pt, drawn; hidden-extension turned off; icon not made"
        )
    }

    @Test("only changed zone events settle StyleController while collapsed and other events do not (SPEC-005 R9)")
    func shouldSettleStyle() {
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        let firstChanged = ZoneEvent.changed(hiddenShown, cause: .click, lengths: .even(900, width: 2560), width: 2560)
        let secondChanged = ZoneEvent.changed(.collapsed, cause: .click, lengths: .even(900, width: 2560), width: 2560)
        let collapsed = ZoneEvent.collapsed(rightAgainstIcon: true, leftOutOfView: true, length: 900)
        let restored = ZoneEvent.restored(.collapsed)

        #expect(firstChanged.shouldSettleStyle)
        #expect(secondChanged.shouldSettleStyle)
        #expect(!collapsed.shouldSettleStyle)
        #expect(!restored.shouldSettleStyle)
    }

    @Test("R6.a of SPEC-FURL-2026-11-19-005: the check that first read the items out of order, then both widths")
    func judgedNamesTheFirstCheck() {
        #expect(
            ZoneEvent.judged(since: .collapse, windowsWidth: 2560, appliedWidth: 1512).logLine
                == "Out of order since the collapse check: windows on a 2560 pt display; lengths for 1512 pt")
        #expect(
            ZoneEvent.judged(since: .afterChange, windowsWidth: 1512, appliedWidth: 1512).logLine
                == "Out of order since the check after a change: windows on a 1512 pt display; lengths for 1512 pt")
        #expect(
            ZoneEvent.judged(since: .itemMove, windowsWidth: 2560, appliedWidth: 2560).logLine
                == "Out of order since the item move: windows on a 2560 pt display; lengths for 2560 pt")
        #expect(!ZoneEvent.judged(since: .collapse, windowsWidth: 2560, appliedWidth: 1512).shouldSettleStyle)
    }

    @Test(
        "R6 of SPEC-FURL-2026-11-19-005: a width NookBar does not know leaves its part of the line out",
        .tags(.negative))
    func judgedWithoutAWidth() {
        #expect(
            ZoneEvent.judged(since: .itemMove, windowsWidth: nil, appliedWidth: nil).logLine
                == "Out of order since the item move")
        #expect(
            ZoneEvent.judged(since: .collapse, windowsWidth: nil, appliedWidth: 1080).logLine
                == "Out of order since the collapse check: lengths for 1080 pt")
        #expect(
            ZoneEvent.judged(since: .afterChange, windowsWidth: 2560, appliedWidth: nil).logLine
                == "Out of order since the check after a change: windows on a 2560 pt display")
    }
}
