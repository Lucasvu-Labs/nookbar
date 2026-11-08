import NookBarCore
import Testing

/// The lengths, visibility and lines of NookBar's dividers and extensions (HIDE-10, HIDE-31, R3, R4).
@Suite("Zone layout")
struct ZoneLayoutTests {
    private func states(
        _ visibility: ZoneVisibility, lines: Bool = true, alwaysHiddenHasItems: Bool = true
    ) -> [ControlItem: ControlState] {
        ZoneLayout.states(
            visibility: visibility, collapsedLength: 1080, lines: lines, alwaysHiddenHasItems: alwaysHiddenHasItems)
    }

    @Test("every zone collapsed: each divider and its extension are 1080 pt and show, with no line")
    func collapsed() {
        let long = ControlState(length: 1080, line: nil)
        #expect(
            states(.collapsed) == [
                .alwaysHiddenDivider: long, .alwaysHiddenExtension: long, .hiddenDivider: long, .hiddenExtension: long,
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
}
