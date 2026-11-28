import Foundation
import NookBarCore
import Testing

/// Where NookBar lays its press shields (R1, R2 of SPEC-FURL-2026-11-24-002), on frames as AppKit reported them on the
/// owner's displays on 2026-11-24.
@Suite("Press shield")
struct PressShieldTests {
    /// The 2560 × 1440 main display with a 30 pt menu bar, in AppKit's coordinates.
    static let lg = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
    /// The 1512 × 982 built-in display right of it, whose menu bar is 32 pt tall.
    static let builtIn = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 458, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 458, width: 1512, height: 950), safeAreaTop: 32)

    static func item(x: Double, width: Double, drawn: Bool = true, visible: Bool = true, y: Double = 1410)
        -> ControlFrame
    {
        ControlFrame(frame: ScreenRect(x: x, y: y, width: width, height: 30), drawn: drawn, visible: visible)
    }

    /// Hidden and Always hidden collapsed on the main display: the hidden extension's window holds the bar from x 1381
    /// to the icon at x 2097, and macOS draws nothing left of it.
    static func collapsed() -> PressShield.Facts {
        PressShield.Facts(
            frames: [
                .icon: item(x: 2097, width: 38),
                .hiddenExtension: item(x: 1381, width: 716),
                .hiddenDivider: item(x: 165, width: 1216, drawn: false),
                .alwaysHiddenExtension: item(x: -551, width: 716, drawn: false),
                .alwaysHiddenDivider: item(x: -1767, width: 1216, drawn: false),
            ],
            lengths: [
                .icon: 22, .hiddenExtension: 700, .hiddenDivider: 1200, .alwaysHiddenExtension: 700,
                .alwaysHiddenDivider: 1200,
            ],
            settled: true, setAside: [])
    }

    /// Every zone shown: a lined divider, an empty extension, and the same for Always hidden.
    static func shown() -> PressShield.Facts {
        PressShield.Facts(
            frames: [
                .icon: item(x: 2097, width: 38),
                .hiddenExtension: item(x: 2081, width: 16),
                .hiddenDivider: item(x: 2056, width: 25),
                .alwaysHiddenExtension: item(x: 1968, width: 16),
                .alwaysHiddenDivider: item(x: 1951, width: 17),
            ],
            lengths: [
                .icon: 22, .hiddenExtension: 0, .hiddenDivider: 9, .alwaysHiddenExtension: 0, .alwaysHiddenDivider: 1,
            ],
            settled: true, setAside: [])
    }

    private func rects(_ facts: PressShield.Facts) -> [ControlItem: ScreenRect] {
        PressShield.rects(for: facts, displays: [Self.lg, Self.builtIn])
    }

    @Test("R1.a: collapsed Hidden's drawn extension is shielded across its window, as tall as the bar")
    func collapsedHidden() {
        #expect(
            rects(Self.collapsed()) == [.hiddenExtension: ScreenRect(x: 1377, y: 1410, width: 720, height: 30)])
    }

    @Test("R1.b: with Hidden shown, collapsed Always hidden's drawn extension is shielded")
    func alwaysHiddenAlone() {
        var facts = Self.shown()
        facts.frames[.alwaysHiddenExtension] = Self.item(x: 1252, width: 716)
        facts.frames[.alwaysHiddenDivider] = Self.item(x: 36, width: 1216, drawn: false)
        facts.lengths[.alwaysHiddenExtension] = 700
        facts.lengths[.alwaysHiddenDivider] = 1200
        #expect(rects(facts) == [.alwaysHiddenExtension: ScreenRect(x: 1248, y: 1410, width: 720, height: 30)])
    }

    @Test(
        "R1.e: the only long item's shield reaches 4 pt left of its window, where macOS still takes a press as the item's"
    )
    func reachesLeftOfTheOnlyLongItem() {
        let shield = rects(Self.collapsed())[.hiddenExtension]
        #expect(shield?.minX == 1377)
        #expect(shield?.maxX == 2097)
        #expect(PressShield.reach == 4)
        // At its display's left edge there is no room to reach into.
        var atTheEdge = Self.collapsed()
        atTheEdge.frames[.hiddenExtension] = Self.item(x: 2, width: 2095)
        #expect(rects(atTheEdge) == [.hiddenExtension: ScreenRect(x: 0, y: 1410, width: 2097, height: 30)])
    }

    @Test("R1.c: two long items drawn at once each get their shield over their own window, with no reach")
    func twoLongItems() {
        var facts = Self.collapsed()
        facts.frames[.hiddenDivider] = Self.item(x: 165, width: 1216)
        #expect(
            rects(facts) == [
                .hiddenDivider: ScreenRect(x: 165, y: 1410, width: 1216, height: 30),
                .hiddenExtension: ScreenRect(x: 1381, y: 1410, width: 716, height: 30),
            ])
    }

    @Test("R2.a: with every zone shown nothing is shielded", .tags(.negative))
    func everyZoneShown() {
        #expect(rects(Self.shown()).isEmpty)
    }

    @Test(
        "R2.b: a long divider set aside on the narrower bar, drawn over the icon, is never shielded", .tags(.negative))
    func setAsideOnTheNarrowerBar() {
        var facts = Self.collapsed()
        facts.frames = [
            .icon: Self.item(x: 3623, width: 38, y: 1408),
            .hiddenDivider: Self.item(x: 2582, width: 1216, y: 1408),
            .hiddenExtension: Self.item(x: 2907, width: 716, drawn: false, y: 1408),
        ]
        facts.setAside = [.hiddenDivider]
        #expect(rects(facts).isEmpty)
        #expect(PressShield.rects(for: facts, displays: [Self.builtIn]).isEmpty)
        // With no wider display connected, the same frames without the check's word would be shielded up to the icon,
        // which is why the set-aside rule stands.
        facts.setAside = []
        #expect(
            PressShield.rects(for: facts, displays: [Self.builtIn])
                == [.hiddenDivider: ScreenRect(x: 2578, y: 1408, width: 1045, height: 32)])
    }

    @Test(
        "R2.b: on a bar narrower than the widest, the longer item of an uneven pair gets no shield, set aside yet or not",
        .tags(.negative))
    func longerItemOnANarrowerBar() {
        // The 1200 pt divider as a narrower bar keeps it, at an old place that reaches over nothing, before any check
        // has set it aside: its frame is not where that bar shows it (review F1).
        var facts = Self.collapsed()
        facts.frames = [
            .icon: Self.item(x: 3535, width: 40, y: 1408),
            .hiddenDivider: Self.item(x: 1957, width: 1216, y: 1408),
            .hiddenExtension: Self.item(x: 902, width: 716, drawn: false, y: 1408),
        ]
        #expect(rects(facts).isEmpty)
        // The shorter item of the pair is one that bar lays out, so it may be shielded there.
        facts.frames[.hiddenDivider] = Self.item(x: 1957, width: 1216, drawn: false, y: 1408)
        facts.frames[.hiddenExtension] = Self.item(x: 2819, width: 716, y: 1408)
        #expect(rects(facts) == [.hiddenExtension: ScreenRect(x: 2815, y: 1408, width: 720, height: 32)])
        // On the widest display's bar the longer item is shielded as any other.
        var onTheWidest = Self.collapsed()
        onTheWidest.frames[.hiddenExtension] = Self.item(x: 1381, width: 716, drawn: false)
        onTheWidest.frames[.hiddenDivider] = Self.item(x: 881, width: 1216)
        #expect(rects(onTheWidest) == [.hiddenDivider: ScreenRect(x: 877, y: 1410, width: 1220, height: 30)])
    }

    @Test(
        "R2.c: a shield ends at the icon's left edge, and an item the icon is not right of gets none", .tags(.negative))
    func endsAtTheIcon() {
        var facts = Self.collapsed()
        facts.frames[.hiddenExtension] = Self.item(x: 1411, width: 716)
        #expect(rects(facts) == [.hiddenExtension: ScreenRect(x: 1407, y: 1410, width: 690, height: 30)])
        facts.frames[.icon] = Self.item(x: 1000, width: 38)
        #expect(rects(facts).isEmpty)
    }

    @Test("R2.d: the collapsed pair's left item, which macOS does not draw, gets no shield", .tags(.negative))
    func leftItemNotDrawn() {
        #expect(rects(Self.collapsed())[.hiddenDivider] == nil)
        #expect(rects(Self.collapsed())[.alwaysHiddenDivider] == nil)
    }

    @Test("R2: a long item on another bar than the icon's is on its way there, and gets no shield", .tags(.negative))
    func onAnotherBarThanTheIcon() {
        // macOS moves NookBar's windows to another display's bar one after another (finding 37): the icon is already on
        // the built-in display's bar, the extension still reads at its place on the main one.
        var facts = Self.collapsed()
        facts.frames[.icon] = Self.item(x: 3535, width: 40, y: 1408)
        #expect(rects(facts).isEmpty)
    }

    @Test("R2.e: a long item still at AppKit's placeholder, x 0, gets no shield", .tags(.negative))
    func placeholder() {
        var facts = Self.collapsed()
        facts.frames[.hiddenExtension] = Self.item(x: 0, width: 716)
        #expect(rects(facts).isEmpty)
    }

    @Test("R2.f: without the icon drawn, the shield covers the long item's own window")
    func iconNotDrawn() {
        var facts = Self.collapsed()
        facts.frames[.icon] = Self.item(x: 2097, width: 38, drawn: false)
        #expect(rects(facts) == [.hiddenExtension: ScreenRect(x: 1377, y: 1410, width: 720, height: 30)])
        facts.frames[.icon] = nil
        #expect(rects(facts) == [.hiddenExtension: ScreenRect(x: 1377, y: 1410, width: 720, height: 30)])
    }

    @Test("R2: an item turned off, or whose window is not on a menu bar, gets no shield", .tags(.negative))
    func offOrOutsideABar() {
        var off = Self.collapsed()
        off.frames[.hiddenExtension] = Self.item(x: 1381, width: 716, visible: false)
        #expect(rects(off).isEmpty)
        var below = Self.collapsed()
        below.frames[.hiddenExtension] = Self.item(x: 1381, width: 716, y: 1200)
        #expect(rects(below).isEmpty)
        var beyond = Self.collapsed()
        beyond.frames[.hiddenExtension] = Self.item(x: 4000, width: 716)
        #expect(rects(beyond).isEmpty)
        #expect(PressShield.rects(for: Self.collapsed(), displays: []).isEmpty)
    }

    @Test("R2: a window that starts left of its display is shielded from the display's left edge only")
    func clippedToTheDisplay() {
        var facts = Self.collapsed()
        facts.frames = [
            .icon: Self.item(x: 3100, width: 38, y: 1408),
            .hiddenExtension: Self.item(x: 2384, width: 716, y: 1408),
        ]
        #expect(rects(facts) == [.hiddenExtension: ScreenRect(x: 2560, y: 1408, width: 540, height: 32)])
    }

    @Test(
        "R2.g: no shield on a display whose menu bar hides itself, though the long item reads as drawn",
        .tags(.negative))
    func selfHidingBar() {
        let barAway = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440))
        #expect(PressShield.rects(for: Self.collapsed(), displays: [barAway]).isEmpty)
        // A notch keeps the bar's rectangle 32 pt tall while the bar is away: still none (the style's own test).
        var onBuiltIn = Self.collapsed()
        onBuiltIn.frames = [
            .icon: Self.item(x: 3623, width: 38, y: 1408),
            .hiddenExtension: Self.item(x: 2907, width: 716, y: 1408),
        ]
        #expect(
            PressShield.rects(for: onBuiltIn, displays: [Self.builtIn])
                == [.hiddenExtension: ScreenRect(x: 2903, y: 1408, width: 720, height: 32)])
        let notchedBarAway = DisplayMetrics(
            frame: Self.builtIn.frame, visibleFrame: Self.builtIn.frame, safeAreaTop: 32)
        #expect(PressShield.rects(for: onBuiltIn, displays: [notchedBarAway]).isEmpty)
    }

    @Test(
        "R2.i: with Mission Control over NookBar's windows none reads as drawn, so nothing is shielded",
        .tags(.negative))
    func coveredByMissionControl() {
        var facts = Self.collapsed()
        for control in facts.frames.keys {
            facts.frames[control]?.drawn = false
        }
        #expect(rects(facts).isEmpty)
    }

    @Test("R3: while a change of the zones is under way nothing is shielded", .tags(.negative))
    func unsettled() {
        var facts = Self.collapsed()
        facts.settled = false
        #expect(rects(facts).isEmpty)
    }

    @Test("R2: the icon itself is never shielded, however long")
    func neverTheIcon() {
        var facts = Self.collapsed()
        facts.lengths[.icon] = 700
        facts.frames[.hiddenExtension] = Self.item(x: 1381, width: 716, drawn: false)
        #expect(rects(facts).isEmpty)
    }

    @Test("R3.b: the log names NookBar's own items and numbers only")
    func logLines() {
        #expect(PressShield.logLine([:]) == "Press shield: off")
        #expect(
            PressShield.logLine(rects(Self.collapsed())) == "Press shield: on over hidden-extension at x 1377, 720 pt")
        var two = Self.collapsed()
        two.frames[.hiddenDivider] = Self.item(x: 165, width: 1216)
        #expect(
            PressShield.logLine(rects(two))
                == "Press shield: on over hidden-divider at x 165, 1216 pt; hidden-extension at x 1381, 716 pt")
    }

    @Test(
        "SPEC-NOOKBAR-2026-11-26-002 R3.a: windowLevel sits above statusWindow (26) on macOS 26 and at menuLevel + 1 (25) on macOS 27+"
    )
    func windowLevelPerOSVersion() {
        #expect(PressShield.windowLevel(menuLevel: 24, statusLevel: 25, osMajorVersion: 26) == 26)
        #expect(PressShield.windowLevel(menuLevel: 24, statusLevel: 25, osMajorVersion: 27) == 25)
        #expect(PressShield.windowLevel(menuLevel: 24, statusLevel: 25, osMajorVersion: 28) == 25)
    }
}
