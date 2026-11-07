import NookBarCore
import Testing

@Suite("Zones")
struct ZoneTests {
    @Test("NookBar starts with every zone shown")
    func startsShown() {
        let visibility = ZoneVisibility.atLaunch
        #expect(Zone.allCases.allSatisfy(visibility.isShown))
    }

    @Test("showing Always hidden shows Hidden too, and hiding Hidden hides Always hidden too")
    func alwaysHiddenSitsBehindHidden() {
        var visibility = ZoneVisibility.collapsed
        #expect(!visibility.isShown(.hidden))
        visibility.show(.alwaysHidden)
        #expect(visibility == .allShown)
        visibility.hide(.hidden)
        #expect(visibility == .collapsed)
    }

    @Test("toggling Hidden leaves Always hidden closed, and Visible is always shown")
    func toggle() {
        var visibility = ZoneVisibility.collapsed
        visibility.toggle(.hidden)
        #expect(visibility.isShown(.hidden))
        #expect(!visibility.isShown(.alwaysHidden))
        visibility.hide(.visible)
        #expect(visibility.isShown(.visible))
        visibility.toggle(.alwaysHidden)
        #expect(visibility == .allShown)
        visibility.toggle(.alwaysHidden)
        #expect(visibility.isShown(.hidden))
        #expect(!visibility.isShown(.alwaysHidden))
    }

    @Test("the bar reads, left to right: the always-hidden divider, the hidden divider, NookBar's icon")
    func controlOrder() {
        #expect(ControlItem.allCases == [.alwaysHiddenDivider, .hiddenDivider, .icon])
        #expect(Zone.alwaysHidden.rawValue == "always-hidden")
    }
}
