import Foundation
import NookBarCore
import Testing

@Suite("Welcome state")
struct WelcomeStateTests {
    @Test("the four steps go about, permissions, Open at login, settings")
    func steps() {
        #expect(WelcomeStep.allCases.map(\.rawValue) == ["about", "permissions", "open-at-login", "settings"])
        #expect(WelcomeStep.allCases.map(\.number) == [1, 2, 3, 4])
        #expect(WelcomeStep.about.previous == nil)
        #expect(WelcomeStep.about.next == .permissions)
        #expect(WelcomeStep.settings.previous == .openAtLogin)
        #expect(WelcomeStep.settings.next == nil)
    }

    @Test("a welcome not done opens at its step, and one done stays closed")
    func stepToShow() {
        #expect(WelcomeState().stepToShow(override: nil) == .about)
        #expect(WelcomeState(done: false, step: .permissions).stepToShow(override: nil) == .permissions)
        #expect(WelcomeState(done: true, step: .permissions).stepToShow(override: nil) == nil)
    }

    @Test("-NookBarOnboarding show opens a done welcome at step 1, and skip keeps any closed")
    func overrides() {
        #expect(WelcomeState(done: true, step: .settings).stepToShow(override: .show) == .about)
        #expect(WelcomeState(done: false, step: .openAtLogin).stepToShow(override: .show) == .openAtLogin)
        #expect(WelcomeState(done: false, step: .permissions).stepToShow(override: .skip) == nil)
        #expect(WelcomeState.Override(rawValue: "show") == .show)
        #expect(WelcomeState.Override(rawValue: "bogus") == nil)
    }

    @Test("a hand-edited step this build does not know reads as the first step", .tags(.negative))
    func unknownStep() throws {
        let state = try JSONDecoder().decode(WelcomeState.self, from: Data(#"{"done": false, "step": "bogus"}"#.utf8))
        #expect(state == WelcomeState(done: false, step: .about))
    }

    @Test("the state writes done and the step's name, and keeps fields it does not know", .tags(.negative))
    func coding() throws {
        let state = try JSONDecoder().decode(
            WelcomeState.self, from: Data(#"{"done": true, "step": "open-at-login", "seenAt": "x"}"#.utf8))
        #expect(state.done)
        #expect(state.step == .openAtLogin)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? NSDictionary
        #expect(written == ["done": true, "step": "open-at-login", "seenAt": "x"])
    }
}
