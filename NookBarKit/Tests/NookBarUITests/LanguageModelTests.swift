import NookBarCore
import NookBarUI
import Testing

@Suite("Language setting")
struct LanguageModelTests {
    private let shipped = ["en", "vi"]

    @Test("starts from the stored choice and offers Same as macOS first")
    func startsFromTheStoredChoice() {
        let model = LanguageModel(store: FakeLanguageStore(["vi"]), restarter: FakeRestarter(), shipped: shipped)
        #expect(model.selection == .language("vi"))
        #expect(model.options == [.system, .language("en"), .language("vi")])
    }

    @Test("choosing a language stores it and asks whether to restart")
    func chooseStoresAndAsks() {
        let store = FakeLanguageStore()
        let model = LanguageModel(store: store, restarter: FakeRestarter(), shipped: shipped)
        model.choose(.language("vi"))
        #expect(store.appleLanguages == ["vi"])
        #expect(model.selection == .language("vi"))
        #expect(model.isAskingToRestart)
    }

    @Test("Same as macOS removes the stored language")
    func systemRemovesTheLanguage() {
        let store = FakeLanguageStore(["vi"])
        let model = LanguageModel(store: store, restarter: FakeRestarter(), shipped: shipped)
        model.choose(.system)
        #expect(store.appleLanguages == nil)
        #expect(model.isAskingToRestart)
    }

    @Test("choosing the language already in use changes nothing")
    func sameChoiceChangesNothing() {
        let store = FakeLanguageStore()
        let model = LanguageModel(store: store, restarter: FakeRestarter(), shipped: shipped)
        model.choose(.system)
        #expect(store.appleLanguages == nil)
        #expect(!model.isAskingToRestart)
    }

    @Test("Later keeps NookBar running and leaves a note with Restart Now")
    func later() {
        let restarter = FakeRestarter()
        let model = LanguageModel(store: FakeLanguageStore(), restarter: restarter, shipped: shipped)
        model.choose(.language("vi"))
        model.restartLater()
        #expect(model.restartIsPending)
        #expect(!model.isAskingToRestart)
        #expect(restarter.restarts == 0)
    }

    @Test("Restart Now restarts NookBar")
    func restartNow() {
        let restarter = FakeRestarter()
        let model = LanguageModel(store: FakeLanguageStore(), restarter: restarter, shipped: shipped)
        model.choose(.language("vi"))
        model.restartNow()
        #expect(restarter.restarts == 1)
    }

    @Test("the picker names Same as macOS, then each language in that language")
    func names() {
        let model = LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: shipped)
        #expect(model.name(of: .system) == "Same as macOS")
        #expect(model.name(of: .language("en")) == "English")
        #expect(model.name(of: .language("vi")) == "Tiếng Việt")
    }
}
