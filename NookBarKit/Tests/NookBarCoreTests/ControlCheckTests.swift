import NookBarCore
import Testing

/// What NookBar reads from AppKit about its own items (HIDE-23, HIDE-31, R1, R3, R9). Frames are windows as AppKit gave
/// them on this Mac on 2026-11-08: an item's window is its length plus 16 pt, and windows sit edge to edge.
@Suite("Control check")
struct ControlCheckTests {
    private func frame(_ x: Double, _ width: Double, drawn: Bool = true, visible: Bool = true) -> ControlFrame {
        ControlFrame(frame: ScreenRect(x: x, y: 1408, width: width, height: 33), drawn: drawn, visible: visible)
    }

    private var hiddenShownOnly: ZoneVisibility {
        var visibility = ZoneVisibility.collapsed
        visibility.show(.hidden)
        return visibility
    }

    /// Every zone shown: the dividers 1 pt and the extensions 0 pt, each extension on the right of its divider, as
    /// items made one after another land.
    private var shown: [ControlItem: ControlFrame] {
        [
            .alwaysHiddenDivider: frame(1932, 17), .alwaysHiddenExtension: frame(1949, 16),
            .hiddenDivider: frame(1965, 17), .hiddenExtension: frame(1982, 16), .icon: frame(1998, 40),
        ]
    }

    /// Every zone collapsed at 1080 pt: the hidden extension against the icon, and the hidden divider, with everything
    /// on its left, out of view.
    private var collapsed: [ControlItem: ControlFrame] {
        [
            .alwaysHiddenDivider: frame(1964, 1096, drawn: false),
            .alwaysHiddenExtension: frame(1981, 1096, drawn: false),
            .hiddenDivider: frame(1981, 1096, drawn: false), .hiddenExtension: frame(902, 1096), .icon: frame(1998, 40),
        ]
    }

    @Test("items in the order of the bar are in order, with nothing to say")
    func inOrder() {
        #expect(ControlCheck.check(shown, visibility: .allShown) == ControlCheck.Report(placement: .inOrder))
        #expect(ControlCheck.check(collapsed, visibility: .collapsed) == ControlCheck.Report(placement: .inOrder))
    }

    @Test("an item not yet made, or at AppKit's placeholder, is still being placed")
    func placing() {
        var some = shown
        some[.alwaysHiddenDivider] = nil
        #expect(ControlCheck.check(some, visibility: .allShown).placement == .placing)
        var atZero = shown
        atZero[.hiddenDivider] = frame(0, 17)
        #expect(ControlCheck.check(atZero, visibility: .allShown).placement == .placing)
        var shared = shown
        shared[.hiddenDivider] = frame(1998, 17)
        #expect(ControlCheck.check(shared, visibility: .allShown).placement == .placing)
    }

    @Test("the icon, a divider or an extension turned off, as System Settings can do, is missing")
    func missing() {
        var icon = shown
        icon[.icon] = frame(1998, 40, visible: false)
        #expect(ControlCheck.check(icon, visibility: .allShown).placement == .missing(.icon))
        var divider = shown
        divider[.hiddenDivider] = frame(1965, 17, visible: false)
        #expect(ControlCheck.check(divider, visibility: .allShown).placement == .missing(.hiddenDivider))
        var extensionItem = shown
        extensionItem[.hiddenExtension] = frame(1982, 16, visible: false)
        #expect(ControlCheck.check(extensionItem, visibility: .allShown).placement == .missing(.hiddenExtension))
    }

    @Test("the always-hidden divider right of the hidden divider is out of order", .tags(.negative))
    func outOfOrder() {
        var swapped = shown
        swapped[.alwaysHiddenDivider] = frame(1965, 17)
        swapped[.hiddenDivider] = frame(1932, 17)
        #expect(ControlCheck.check(swapped, visibility: .allShown).placement == .outOfOrder)
        var iconLeft = shown
        iconLeft[.icon] = frame(1892, 40)
        #expect(ControlCheck.check(iconLeft, visibility: .allShown).placement == .outOfOrder)
    }

    @Test("each pair may sit either way round, as long as its two items touch")
    func eitherWayRound() {
        var swapped = shown
        swapped[.alwaysHiddenExtension] = frame(1932, 16)
        swapped[.alwaysHiddenDivider] = frame(1948, 17)
        swapped[.hiddenExtension] = frame(1965, 16)
        swapped[.hiddenDivider] = frame(1981, 17)
        #expect(ControlCheck.check(swapped, visibility: .allShown) == ControlCheck.Report(placement: .inOrder))
        var collapsedLeft = collapsed
        collapsedLeft[.hiddenExtension] = frame(1981, 1096, drawn: false)
        collapsedLeft[.hiddenDivider] = frame(902, 1096)
        let report = ControlCheck.check(collapsedLeft, visibility: .collapsed)
        #expect(report == ControlCheck.Report(placement: .inOrder))
    }

    @Test("an item of the hidden pair left of the always-hidden pair is out of order", .tags(.negative))
    func pairsOutOfOrder() {
        // As the Debug build saw on 2026-11-08 after macOS turned both extensions on again left of the always-hidden
        // divider.
        let mixed: [ControlItem: ControlFrame] = [
            .alwaysHiddenExtension: frame(1922, 16), .hiddenExtension: frame(1938, 16),
            .alwaysHiddenDivider: frame(1954, 17), .hiddenDivider: frame(1971, 25), .icon: frame(1996, 38),
        ]
        #expect(ControlCheck.check(mixed, visibility: .allShown).placement == .outOfOrder)
    }

    @Test("an extension away from its divider is out of order", .tags(.negative))
    func extensionAway() {
        var away = collapsed
        away[.hiddenDivider] = frame(100, 616)
        away[.hiddenExtension] = frame(1382, 616)
        let report = ControlCheck.check(away, visibility: .collapsed)
        #expect(report.placement == .outOfOrder)
    }

    @Test("a long item whose frame reaches over the item on its right was dropped by macOS")
    func dropped() {
        var dropped = collapsed
        dropped[.hiddenExtension] = frame(1981, 1096)
        #expect(ControlCheck.check(dropped, visibility: .collapsed).dropped == .hiddenExtension)
        var divider = collapsed
        divider[.hiddenDivider] = frame(886, 1096)
        divider[.hiddenExtension] = frame(902, 1096)
        #expect(ControlCheck.check(divider, visibility: .collapsed).dropped == .hiddenDivider)
    }

    @Test("Hidden collapsed with its divider still drawn may leave its items in view")
    func hiddenMayShow() {
        var short = collapsed
        short[.hiddenDivider] = frame(766, 616)
        short[.hiddenExtension] = frame(1382, 616)
        let report = ControlCheck.check(short, visibility: .collapsed)
        #expect(report.placement == .inOrder)
        #expect(report.hiddenMayShow)
        #expect(!ControlCheck.check(collapsed, visibility: .collapsed).hiddenMayShow)
        #expect(!ControlCheck.check(shown, visibility: .allShown).hiddenMayShow)
    }

    @Test("the icon turned on but not drawn, the order right, has no room; the zones keep their state")
    func iconWithoutRoom() {
        var full = shown
        full[.icon] = frame(1998, 40, drawn: false)
        let report = ControlCheck.check(full, visibility: hiddenShownOnly)
        #expect(report.placement == .inOrder)
        #expect(report.iconWithoutRoom)
        #expect(!ControlCheck.check(shown, visibility: .allShown).iconWithoutRoom)
    }

    // MARK: - An uneven pair on a narrower display's bar (SPEC-FURL-2026-11-20-001)

    /// The built-in display's bar in use, Hidden collapsed at 1080 and 637 pt, as G11 read it on 2026-11-20 (run 6,
    /// C0): the extension finds no room between the notch and the icon, and the divider keeps its old place, drawn and
    /// reaching over the icon.
    private var setAsideFrames: [ControlItem: ControlFrame] {
        [
            .alwaysHiddenDivider: frame(3549, 17, drawn: false), .alwaysHiddenExtension: frame(3566, 16, drawn: false),
            .hiddenDivider: frame(3582, 1096), .hiddenExtension: frame(3607, 653, drawn: false),
            .icon: frame(3623, 32),
        ]
    }

    private func expecting(
        divider: Double = 1080, extension extensionLength: Double = 637, alwaysHidden: (Double, Double) = (1, 0),
        narrowerBar: Bool = true
    ) -> ControlCheck.Expectation {
        ControlCheck.Expectation(
            lengths: [
                .alwaysHiddenDivider: alwaysHidden.0, .alwaysHiddenExtension: alwaysHidden.1,
                .hiddenDivider: divider, .hiddenExtension: extensionLength,
            ], narrowerBar: narrowerBar)
    }

    @Test("R2.a: on a narrower bar, an uneven pair's long item at its old place is set aside, either way round")
    func longItemSetAsideOnANarrowerBar() {
        #expect(
            ControlCheck.check(setAsideFrames, visibility: .collapsed, expecting: expecting())
                == ControlCheck.Report(placement: .inOrder, setAside: [.hiddenDivider]))
        var mirrored = setAsideFrames
        mirrored[.hiddenDivider] = frame(3582, 653, drawn: false)
        mirrored[.hiddenExtension] = frame(3607, 1096)
        #expect(
            ControlCheck.check(mirrored, visibility: .collapsed, expecting: expecting(divider: 637, extension: 1080))
                == ControlCheck.Report(placement: .inOrder, setAside: [.hiddenExtension]))
    }

    @Test("R2.g: with Always hidden collapsed too, both dividers are set aside and nothing is dropped")
    func bothLongItemsSetAside() {
        // Pb of G11 run 6: both dividers kept.
        var both = setAsideFrames
        both[.alwaysHiddenDivider] = frame(3549, 1096)
        both[.alwaysHiddenExtension] = frame(3566, 653, drawn: false)
        #expect(
            ControlCheck.check(both, visibility: .collapsed, expecting: expecting(alwaysHidden: (1080, 637)))
                == ControlCheck.Report(placement: .inOrder, setAside: [.alwaysHiddenDivider, .hiddenDivider]))
    }

    @Test("R2.f: the long item set aside while the short one is still drawn leaves the hidden items maybe in view")
    func setAsideWithShortDrawnMayShow() {
        var frames = setAsideFrames
        frames[.hiddenExtension] = frame(2970, 653)
        frames[.hiddenDivider] = frame(3606, 1096)
        #expect(
            ControlCheck.check(frames, visibility: .collapsed, expecting: expecting())
                == ControlCheck.Report(placement: .inOrder, hiddenMayShow: true, setAside: [.hiddenDivider]))
    }

    @Test(
        "R2, R3.d: both dividers kept at their old place on the LG, behind Hidden's extension, are a drop, not disorder"
    )
    func longItemsKeptOnTheWidestAreADrop() {
        // As the fake laid the LG out with a 1000 pt hold limit (2026-11-20): the extensions placed, the dividers kept.
        let frames: [ControlItem: ControlFrame] = [
            .alwaysHiddenDivider: frame(1924, 1096), .alwaysHiddenExtension: frame(692, 653),
            .hiddenDivider: frame(1957, 1096), .hiddenExtension: frame(1345, 653), .icon: frame(1998, 40),
        ]
        let both = expecting(alwaysHidden: (1080, 637), narrowerBar: false)
        #expect(
            ControlCheck.check(frames, visibility: .collapsed, expecting: both)
                == ControlCheck.Report(placement: .inOrder, dropped: .alwaysHiddenDivider))
        #expect(ControlCheck.check(frames, visibility: .collapsed, expecting: nil).placement == .outOfOrder)
    }

    @Test("R2.g: with the icon not drawn, a divider reached over only by the other kept divider is set aside too")
    func longItemReachedOverByAKeptOneIsSetAside() {
        var frames = setAsideFrames
        frames[.alwaysHiddenDivider] = frame(3549, 1096)
        frames[.alwaysHiddenExtension] = frame(3566, 653, drawn: false)
        frames[.icon] = frame(3623, 32, drawn: false)
        #expect(
            ControlCheck.check(frames, visibility: .collapsed, expecting: expecting(alwaysHidden: (1080, 637)))
                == ControlCheck.Report(
                    placement: .inOrder, iconWithoutRoom: true, setAside: [.alwaysHiddenDivider, .hiddenDivider]))
    }

    @Test(
        "R2, review F9: a short item reaching over a long one is a drop, never hidden by setting that one aside",
        .tags(.negative))
    func shortItemOverALongOneIsADrop() {
        var frames = setAsideFrames
        frames[.alwaysHiddenExtension] = frame(3480, 653)
        frames[.icon] = frame(3623, 32, drawn: false)
        #expect(
            ControlCheck.check(frames, visibility: .collapsed, expecting: expecting(alwaysHidden: (1080, 637)))
                == ControlCheck.Report(placement: .inOrder, dropped: .alwaysHiddenExtension))
    }

    @Test("R2.b to R2.e: the set-aside hides no real drop, disorder, missing or unplaced item", .tags(.negative))
    func setAsideMasksNothingElse() {
        let dropped = ControlCheck.Report(placement: .inOrder, dropped: .hiddenDivider)
        // R2.b: on the widest display's bar.
        #expect(
            ControlCheck.check(setAsideFrames, visibility: .collapsed, expecting: expecting(narrowerBar: false))
                == dropped)
        // An even pair sets aside no single item: on a narrower bar it is not judged at all (R2.a of
        // SPEC-FURL-2026-11-21-009), and on the widest bar its left item is a drop.
        #expect(
            ControlCheck.check(setAsideFrames, visibility: .collapsed, expecting: expecting(extension: 1080)).placement
                == .unjudged)
        #expect(
            ControlCheck.check(
                setAsideFrames, visibility: .collapsed, expecting: expecting(extension: 1080, narrowerBar: false))
                == dropped)
        // R2.c: the short item over the icon.
        var short = setAsideFrames
        short[.hiddenDivider] = frame(3582, 1096, drawn: false)
        short[.hiddenExtension] = frame(3607, 653)
        #expect(
            ControlCheck.check(short, visibility: .collapsed, expecting: expecting())
                == ControlCheck.Report(placement: .inOrder, dropped: .hiddenExtension))
        // R2.d: a window 988 pt wide where 1080 pt was set.
        var narrow = setAsideFrames
        narrow[.hiddenDivider] = frame(3582, 988)
        #expect(ControlCheck.check(narrow, visibility: .collapsed, expecting: expecting()) == dropped)
        // R2.e: the long item's old frame right of the icon.
        var right = setAsideFrames
        right[.hiddenDivider] = frame(3700, 1096)
        #expect(ControlCheck.check(right, visibility: .collapsed, expecting: expecting()).placement == .outOfOrder)
        // A shown zone sets nothing aside.
        #expect(ControlCheck.check(setAsideFrames, visibility: .allShown, expecting: expecting()) == dropped)
        // Missing and placing come first.
        var off = setAsideFrames
        off[.hiddenExtension] = frame(3607, 653, drawn: false, visible: false)
        #expect(
            ControlCheck.check(off, visibility: .collapsed, expecting: expecting()).placement
                == .missing(.hiddenExtension))
        var zero = setAsideFrames
        zero[.icon] = frame(0, 40)
        #expect(ControlCheck.check(zero, visibility: .collapsed, expecting: expecting()).placement == .placing)
        // Without an expectation, today's result.
        #expect(ControlCheck.check(setAsideFrames, visibility: .collapsed, expecting: nil) == dropped)
        #expect(
            ControlCheck.check(shown, visibility: .allShown, expecting: nil)
                == ControlCheck.Report(placement: .inOrder))
        #expect(
            ControlCheck.check(collapsed, visibility: .collapsed, expecting: nil)
                == ControlCheck.Report(placement: .inOrder))
    }

    // MARK: - The widest display's even pair on a narrower display's bar (SPEC-FURL-2026-11-21-009)

    /// The built-in display's bar with the LG's 1080 pt even pair collapsed: both hidden items kept at their old place,
    /// drawn and reaching over their neighbours, as that bar keeps a long item (finding 39); Always hidden compact.
    private var evenKeptFrames: [ControlItem: ControlFrame] {
        [
            .alwaysHiddenDivider: frame(3549, 17, drawn: false), .alwaysHiddenExtension: frame(3566, 16, drawn: false),
            .hiddenDivider: frame(3582, 1096), .hiddenExtension: frame(3607, 1096), .icon: frame(3623, 32),
        ]
    }

    @Test(
        "R2.a of SPEC-FURL-2026-11-21-009: on a narrower bar an even pair collapsed long is unjudged, kept, misplaced or unplaced"
    )
    func evenPairOnANarrowerBarIsUnjudged() {
        let even = expecting(extension: 1080)
        #expect(
            ControlCheck.check(evenKeptFrames, visibility: .collapsed, expecting: even)
                == ControlCheck.Report(
                    placement: .unjudged, hiddenMayShow: true, setAside: [.hiddenDivider, .hiddenExtension]))
        // Out of order, as the 1080 pt pair read on the built-in bar at 11:22:34 (finding 37).
        var misplaced = evenKeptFrames
        misplaced[.alwaysHiddenDivider] = frame(3700, 17)
        #expect(ControlCheck.check(misplaced, visibility: .collapsed, expecting: even).placement == .unjudged)
        // Unplaced, as a pair the bar in use dropped (finding 38).
        var unplaced = evenKeptFrames
        unplaced[.hiddenExtension] = frame(0, 1096)
        #expect(ControlCheck.check(unplaced, visibility: .collapsed, expecting: even).placement == .unjudged)
        // Always hidden collapsed long too: its pair comes first, each divider before its extension.
        #expect(
            ControlCheck.check(
                evenKeptFrames, visibility: .collapsed,
                expecting: expecting(extension: 1080, alwaysHidden: (1080, 1080))
            ).setAside == [.alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenExtension])
    }

    @Test(
        "R2.b, R2.d, R2.f of SPEC-FURL-2026-11-21-009: the even pair is judged on the widest bar and with every zone shown, and an item turned off or not made reads as before",
        .tags(.negative))
    func evenPairJudgedElsewhere() {
        let even = expecting(extension: 1080)
        // R2.b: the same frames on the widest display's bar are a drop of the left item.
        let dropped = ControlCheck.Report(placement: .inOrder, dropped: .hiddenDivider)
        #expect(
            ControlCheck.check(
                evenKeptFrames, visibility: .collapsed, expecting: expecting(extension: 1080, narrowerBar: false))
                == dropped)
        #expect(ControlCheck.check(evenKeptFrames, visibility: .collapsed, expecting: nil) == dropped)
        // R2.d: an item turned off, and an item not made, come first.
        var off = evenKeptFrames
        off[.hiddenExtension] = frame(3607, 1096, visible: false)
        #expect(
            ControlCheck.check(off, visibility: .collapsed, expecting: even).placement == .missing(.hiddenExtension))
        var notMade = evenKeptFrames
        notMade[.hiddenExtension] = nil
        #expect(ControlCheck.check(notMade, visibility: .collapsed, expecting: even).placement == .placing)
        // R2.f: with every zone shown no long pair is collapsed, so a narrower bar's frames out of order read so.
        let shownLengths = ControlCheck.Expectation(
            lengths: [.alwaysHiddenDivider: 1, .alwaysHiddenExtension: 0, .hiddenDivider: 1, .hiddenExtension: 0],
            narrowerBar: true)
        var swapped = shown
        swapped[.alwaysHiddenDivider] = frame(1965, 17)
        swapped[.hiddenDivider] = frame(1932, 17)
        #expect(ControlCheck.check(swapped, visibility: .allShown, expecting: shownLengths).placement == .outOfOrder)
        #expect(
            ControlCheck.check(shown, visibility: .allShown, expecting: shownLengths)
                == ControlCheck.Report(placement: .inOrder))
    }
}
