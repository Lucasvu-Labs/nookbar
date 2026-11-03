import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

@Suite("MainMenu")
@MainActor
struct MainMenuTests {
    @Test("the hidden main menu carries the keys the Settings window relies on")
    func keyEquivalents() {
        let items = MainMenu.make().items.flatMap { $0.submenu?.items ?? [] }
        let keys = Dictionary(uniqueKeysWithValues: items.map { ($0.keyEquivalent, $0.action) })

        #expect(keys["q"] == #selector(NSApplication.terminate(_:)))
        #expect(keys["w"] == #selector(NSWindow.performClose(_:)))
        #expect(keys["c"] == #selector(NSText.copy(_:)))
        #expect(keys["a"] == #selector(NSText.selectAll(_:)))
        #expect(items.allSatisfy { $0.target == nil })
    }

    @Test(
        "every clickable item in the Furl right-click menu dispatches its handler without colliding with NSObject.perform(_:)"
    )
    func furlMenuActionsDispatch() throws {
        let fixture = Fixture(
            bar: SimulatedMenuBar(slots: [
                .control(.alwaysHiddenDivider), .control(.hiddenDivider), .control(.master), .item("app/a"),
            ]))
        let model = FurlModel(services: fixture.services) { _ in FakeMenuBar() }
        model.notice = Texts.needsAccessibility
        let menu = FurlMenu.make(model: model)

        let actionable = menu.items.filter { !$0.isSeparatorItem }
        #expect(actionable.allSatisfy { $0.isEnabled && $0.action != nil })
        for item in actionable {
            let action = try #require(item.action)
            #expect(action != NSSelectorFromString("performSelector:"))
            #expect(item.target?.responds(to: action) == true)
        }

        let showHidden = try #require(actionable.first)
        #expect(!model.menuBar.state.hiddenShown)
        _ = showHidden.target?.perform(showHidden.action, with: showHidden)
        #expect(model.menuBar.state.hiddenShown)
    }
}
