import NookBarCore
import Testing

/// The lengths, visibility and lines of NookBar's dividers and extensions (HIDE-10, HIDE-31, R3, R4).
@Suite("Zone layout")
struct ZoneLayoutTests {
    private func states(
        _ visibility: ZoneVisibility, lines: Bool = true, alwaysHiddenHasItems: Bool = true
    ) -> [ControlItem: ControlState] {
        ZoneLayout.states(
            visibility: visibility, collapsed: .even(1080, width: 2560), lines: lines,
            alwaysHiddenHasItems: alwaysHiddenHasItems)
    }

    @Test("R2.a of SPEC-FURL-2026-11-19-002: with the Arrow gap a shown zone's extension is 9 pt with an arrow")
    func arrowShown() {
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        let arrow = ZoneLayout.states(
            visibility: hiddenShown, collapsed: .even(1080, width: 2560), lines: true, alwaysHiddenHasItems: true,
            gap: .arrow)
        let blank = states(hiddenShown)
        #expect(arrow[.hiddenExtension] == ControlState(length: 9, line: .arrow))
        #expect(arrow[.hiddenDivider] == blank[.hiddenDivider])
        #expect(arrow[.alwaysHiddenDivider] == blank[.alwaysHiddenDivider])
        #expect(arrow[.alwaysHiddenExtension] == blank[.alwaysHiddenExtension])
        let unlined = ZoneLayout.states(
            visibility: hiddenShown, collapsed: .even(1080, width: 2560), lines: false, alwaysHiddenHasItems: true,
            gap: .arrow)
        #expect(unlined[.hiddenDivider] == ControlState(length: 1, line: nil))
        #expect(unlined[.hiddenExtension] == ControlState(length: 9, line: .arrow))
        let all = ZoneLayout.states(
            visibility: .allShown, collapsed: .even(1080, width: 2560), lines: true, alwaysHiddenHasItems: true,
            gap: .arrow)
        #expect(all[.alwaysHiddenExtension] == ControlState(length: 9, line: .arrow))
        #expect(all[.hiddenExtension] == ControlState(length: 9, line: .arrow))
    }

    @Test(
        "R2.b, R2.c: with the Arrow gap a collapsed pair, or an Always hidden confirmed empty, has no arrow",
        .tags(.negative))
    func arrowCollapsedOrEmpty() {
        let collapsed = ZoneLayout.states(
            visibility: .collapsed, collapsed: .even(1080, width: 2560), lines: true, alwaysHiddenHasItems: true,
            gap: .arrow)
        #expect(collapsed == states(.collapsed))
        let empty = ZoneLayout.states(
            visibility: .allShown, collapsed: .even(1080, width: 2560), lines: true, alwaysHiddenHasItems: false,
            alwaysHiddenEmpty: true, gap: .arrow)
        #expect(empty[.alwaysHiddenExtension] == ControlState(length: 0, line: nil))
        #expect(empty[.hiddenExtension] == ControlState(length: 9, line: .arrow))
    }

    @Test(
        "R5.b of SPEC-FURL-2026-11-19-002: with the Blank gap every shown zone's extension stays at 0 pt with no mark")
    func blankShownExtensions() {
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        for visibility in [hiddenShown, .allShown] {
            for lines in [true, false] {
                for items in [true, false] {
                    let result = ZoneLayout.states(
                        visibility: visibility, collapsed: .even(1080, width: 2560), lines: lines,
                        alwaysHiddenHasItems: items,
                        gap: .blank)
                    for zone in [Zone.hidden, .alwaysHidden] where visibility.isShown(zone) {
                        let item = ControlItem.extensionItem(of: zone)
                        #expect(item.flatMap { result[$0] } == ControlState(length: 0, line: nil))
                    }
                }
            }
        }
    }

    @Test("every zone collapsed: each pair is 1080 pt and shows with no line, and the filler is 0 pt unless given one")
    func collapsed() {
        let long = ControlState(length: 1080, line: nil)
        #expect(
            states(.collapsed) == [
                .alwaysHiddenDivider: long, .alwaysHiddenExtension: long, .hiddenDivider: long, .hiddenExtension: long,
                .hiddenFiller: ControlState(length: 0, line: nil),
            ])
    }

    @Test("Hidden shown with lines on: its divider is 9 pt with a solid line and its extension stays on at 0 pt")
    func hiddenShown() {
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        let result = states(visibility)
        #expect(result[.hiddenDivider] == ControlState(length: 9, line: .solid))
        #expect(result[.hiddenExtension] == ControlState(length: 0, line: nil))
        #expect(result[.alwaysHiddenDivider] == ControlState(length: 1080, line: nil))
        #expect(result[.alwaysHiddenExtension] == ControlState(length: 1080, line: nil))
    }

    @Test("every zone shown: the always-hidden divider draws a dashed line when that zone has items")
    func allShown() {
        let result = states(.allShown)
        #expect(result[.alwaysHiddenDivider] == ControlState(length: 9, line: .dashed))
        #expect(result[.alwaysHiddenExtension] == ControlState(length: 0, line: nil))
        #expect(result[.hiddenDivider] == ControlState(length: 9, line: .solid))
    }

    @Test("lines off, or Always hidden without items, leave a 1 pt divider with no line", .tags(.negative))
    func noLines() {
        let off = states(.allShown, lines: false)
        #expect(off[.hiddenDivider] == ControlState(length: 1, line: nil))
        #expect(off[.alwaysHiddenDivider] == ControlState(length: 1, line: nil))
        let empty = states(.allShown, alwaysHiddenHasItems: false)
        #expect(empty[.alwaysHiddenDivider] == ControlState(length: 1, line: nil))
        #expect(empty[.hiddenDivider] == ControlState(length: 9, line: .solid))
    }

    @Test("the icon is never in the layout: its length is AppKit's square length", .tags(.negative))
    func iconLeftAlone() {
        #expect(states(.collapsed)[.icon] == nil)
        #expect(states(.allShown)[.icon] == nil)
    }

    @Test("Always hidden confirmed empty stays at 1 pt and 0 pt even when collapsed, while Hidden still collapses")
    func alwaysHiddenConfirmedEmptyStaysCompact() {
        let collapsed = ZoneLayout.states(
            visibility: .collapsed, collapsed: .even(1080, width: 2560), lines: true, alwaysHiddenHasItems: false,
            alwaysHiddenEmpty: true)
        #expect(collapsed[.alwaysHiddenDivider] == ControlState(length: 1, line: nil))
        #expect(collapsed[.alwaysHiddenExtension] == ControlState(length: 0, line: nil))
        #expect(collapsed[.hiddenDivider] == ControlState(length: 1080, line: nil))
        #expect(collapsed[.hiddenExtension] == ControlState(length: 1080, line: nil))

        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        let openHidden = ZoneLayout.states(
            visibility: hiddenShown, collapsed: .even(1080, width: 2560), lines: true, alwaysHiddenHasItems: false,
            alwaysHiddenEmpty: true)
        #expect(openHidden[.alwaysHiddenDivider] == ControlState(length: 1, line: nil))
        #expect(openHidden[.alwaysHiddenExtension] == ControlState(length: 0, line: nil))
        #expect(openHidden[.hiddenDivider] == ControlState(length: 9, line: .solid))
        #expect(openHidden[.hiddenExtension] == ControlState(length: 0, line: nil))
    }

    @Test("Always hidden unread or non-empty still collapses with the pair", .tags(.negative))
    func alwaysHiddenUnreadStillCollapses() {
        let unread = ZoneLayout.states(
            visibility: .collapsed, collapsed: .even(1080, width: 2560), lines: true, alwaysHiddenHasItems: false,
            alwaysHiddenEmpty: false)
        #expect(unread[.alwaysHiddenDivider] == ControlState(length: 1080, line: nil))
        #expect(unread[.alwaysHiddenExtension] == ControlState(length: 1080, line: nil))
    }

    @Test("R1.a, R1.c of SPEC-FURL-2026-11-20-001: an uneven pair gives each divider 1080 pt and each extension 637 pt")
    func unevenPair() {
        let pair = CollapsedPair(dividerLength: 1080, extensionLength: 637, narrowestWidth: 1512, widestWidth: 2560)
        let collapsed = ZoneLayout.states(
            visibility: .collapsed, collapsed: pair, lines: true, alwaysHiddenHasItems: true)
        #expect(collapsed[.hiddenDivider] == ControlState(length: 1080))
        #expect(collapsed[.hiddenExtension] == ControlState(length: 637))
        #expect(collapsed[.alwaysHiddenDivider] == ControlState(length: 1080))
        #expect(collapsed[.alwaysHiddenExtension] == ControlState(length: 637))
        var hiddenShown = ZoneVisibility.collapsed
        hiddenShown.show(.hidden)
        let shown = ZoneLayout.states(visibility: hiddenShown, collapsed: pair, lines: true, alwaysHiddenHasItems: true)
        #expect(shown[.alwaysHiddenDivider] == ControlState(length: 1080))
        #expect(shown[.alwaysHiddenExtension] == ControlState(length: 637))
        #expect(shown[.hiddenDivider] == ControlState(length: 9, line: .solid))
        #expect(shown[.hiddenExtension] == ControlState(length: 0))
        let empty = ZoneLayout.states(
            visibility: .collapsed, collapsed: pair, lines: true, alwaysHiddenHasItems: false, alwaysHiddenEmpty: true)
        #expect(empty[.alwaysHiddenDivider] == ControlState(length: 1))
        #expect(empty[.alwaysHiddenExtension] == ControlState(length: 0))
        #expect(empty[.hiddenDivider] == ControlState(length: 1080))
        #expect(empty[.hiddenExtension] == ControlState(length: 637))
    }

    @Test(
        "R2.a, R2.b, R2.c of SPEC-FURL-2026-11-24-005: trimmed shown controls use 1 pt unlined and 9 pt lined or arrow")
    func trimmedShownStates() {
        let pair = CollapsedPair(dividerLength: 1200, extensionLength: 700, narrowestWidth: 1512, widestWidth: 2560)
        let unlined = ZoneLayout.states(
            visibility: .allShown, collapsed: pair, lines: false, alwaysHiddenHasItems: true, gap: .blank,
            trimMargins: true)
        for control in [
            ControlItem.alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenFiller, .hiddenExtension,
        ] {
            #expect(unlined[control] == ControlState(length: 1, line: nil, trimmed: true))
        }

        let linedArrow = ZoneLayout.states(
            visibility: .allShown, collapsed: pair, lines: true, alwaysHiddenHasItems: true, gap: .arrow,
            trimMargins: true)
        #expect(linedArrow[.alwaysHiddenDivider] == ControlState(length: 9, line: .dashed, trimmed: true))
        #expect(linedArrow[.alwaysHiddenExtension] == ControlState(length: 9, line: .arrow, trimmed: true))
        #expect(linedArrow[.hiddenDivider] == ControlState(length: 9, line: .solid, trimmed: true))
        #expect(linedArrow[.hiddenFiller] == ControlState(length: 1, line: nil, trimmed: true))
        #expect(linedArrow[.hiddenExtension] == ControlState(length: 9, line: .arrow, trimmed: true))

        let collapsedEmptyAlways = ZoneLayout.states(
            visibility: .collapsed, collapsed: pair, lines: true, alwaysHiddenHasItems: false, alwaysHiddenEmpty: true,
            gap: .arrow, fillerLength: 117, trimMargins: true)
        #expect(collapsedEmptyAlways[.alwaysHiddenDivider] == ControlState(length: 1, line: nil, trimmed: true))
        #expect(collapsedEmptyAlways[.alwaysHiddenExtension] == ControlState(length: 1, line: nil, trimmed: true))
        #expect(collapsedEmptyAlways[.hiddenDivider] == ControlState(length: 1200, line: nil, trimmed: false))
        #expect(collapsedEmptyAlways[.hiddenFiller] == ControlState(length: 117, line: nil, trimmed: false))
        #expect(collapsedEmptyAlways[.hiddenExtension] == ControlState(length: 700, line: nil, trimmed: false))
    }

    @Test(
        "R1.b of SPEC-FURL-2026-11-25-001 and R2.d of SPEC-FURL-2026-11-24-005: selective untrimmedControls untrims only requested controls, and 1 pt windows pass checks",
        .tags(.negative))
    func selectiveUntrimmedControlsAndOnePointChecks() {
        let pair = CollapsedPair(dividerLength: 1200, extensionLength: 700, narrowestWidth: 1512, widestWidth: 2560)
        let partial = ZoneLayout.states(
            visibility: .allShown, collapsed: pair, lines: false, alwaysHiddenHasItems: true, gap: .blank,
            trimMargins: true, untrimmedControls: [.alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider])
        #expect(partial[.alwaysHiddenDivider] == ControlState(length: 1, line: nil, trimmed: false))
        #expect(partial[.alwaysHiddenExtension] == ControlState(length: 0, line: nil, trimmed: false))
        #expect(partial[.hiddenDivider] == ControlState(length: 1, line: nil, trimmed: false))
        #expect(partial[.hiddenFiller] == ControlState(length: 1, line: nil, trimmed: true))
        #expect(partial[.hiddenExtension] == ControlState(length: 1, line: nil, trimmed: true))

        let full = ZoneLayout.states(
            visibility: .allShown, collapsed: pair, lines: false, alwaysHiddenHasItems: true, gap: .blank,
            trimMargins: true, untrimmedControls: ControlItem.zoneControls)
        #expect(full[.alwaysHiddenDivider] == ControlState(length: 1, line: nil, trimmed: false))
        #expect(full[.alwaysHiddenExtension] == ControlState(length: 0, line: nil, trimmed: false))
        #expect(full[.hiddenDivider] == ControlState(length: 1, line: nil, trimmed: false))
        #expect(full[.hiddenFiller] == ControlState(length: 0, line: nil, trimmed: false))
        #expect(full[.hiddenExtension] == ControlState(length: 0, line: nil, trimmed: false))

        let frames: [ControlItem: ControlFrame] = [
            .alwaysHiddenDivider: ControlFrame(frame: ScreenRect(x: 1983, y: 1410, width: 1, height: 30)),
            .alwaysHiddenExtension: ControlFrame(frame: ScreenRect(x: 1984, y: 1410, width: 1, height: 30)),
            .hiddenDivider: ControlFrame(frame: ScreenRect(x: 1985, y: 1410, width: 1, height: 30)),
            .hiddenFiller: ControlFrame(frame: ScreenRect(x: 1986, y: 1410, width: 1, height: 30)),
            .hiddenExtension: ControlFrame(frame: ScreenRect(x: 1987, y: 1410, width: 1, height: 30)),
            .icon: ControlFrame(frame: ScreenRect(x: 1988, y: 1410, width: 38, height: 30)),
        ]
        let report = ControlCheck.check(frames, visibility: .allShown)
        #expect(report.placement == .inOrder)
        #expect(report.fillerInPlace)
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        let shields = PressShield.rects(
            for: PressShield.Facts(
                frames: frames,
                lengths: [
                    .alwaysHiddenDivider: 1, .alwaysHiddenExtension: 1, .hiddenDivider: 1, .hiddenFiller: 1,
                    .hiddenExtension: 1,
                ],
                settled: true, setAside: []),
            displays: [display])
        #expect(shields.isEmpty)
    }
}
