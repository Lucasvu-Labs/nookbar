import Testing

@testable import NookBarUI

@Suite("LanguageModel")
@MainActor
struct LanguageModelTests {
    @Test("a new choice is saved at once and waits for a restart; going back to the first one does not")
    func choose() {
        let store = FakeLanguageStore(chosen: nil)
        let language = LanguageModel(store: store, relauncher: FakeRelauncher())
        #expect(language.available == ["en", "vi"])
        #expect(language.chosen == nil)
        #expect(!language.waitsForRestart)

        language.choose("vi")
        #expect(store.chosen() == "vi")
        #expect(language.chosen == "vi")
        #expect(language.waitsForRestart)

        language.choose(nil)
        #expect(store.chosen() == nil)
        #expect(!language.waitsForRestart)
    }

    @Test("picking the language macOS already gives Furl needs no restart")
    func systemLanguage() {
        let language = LanguageModel(
            store: FakeLanguageStore(chosen: nil, systemLanguage: "vi"), relauncher: FakeRelauncher())
        language.choose("vi")
        #expect(!language.waitsForRestart)
        language.choose("en")
        #expect(language.waitsForRestart)

        let pinned = LanguageModel(
            store: FakeLanguageStore(chosen: "vi", systemLanguage: "vi"), relauncher: FakeRelauncher())
        pinned.choose(nil)
        #expect(!pinned.waitsForRestart)
    }

    @Test("restarting relaunches Furl, and a relaunch that cannot start is shown")
    func restart() {
        let relauncher = FakeRelauncher()
        let language = LanguageModel(store: FakeLanguageStore(chosen: "en"), relauncher: relauncher)
        language.choose("vi")

        language.restart()
        #expect(relauncher.relaunches == 1)
        #expect(language.restartError == nil)

        relauncher.fail()
        language.restart()
        #expect(relauncher.relaunches == 1)
        #expect(language.restartError != nil)

        language.choose("en")
        #expect(language.restartError == nil)
    }

    @Test("Furl's model starts with the saved choice")
    func modelReadsTheChoice() {
        let fixture = Fixture()
        fixture.language.choose("vi")
        let model = FurlModel(services: fixture.services) { _ in FakeMenuBar() }
        #expect(model.language.chosen == "vi")
        #expect(!model.language.waitsForRestart)
    }
}
