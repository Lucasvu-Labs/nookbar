import NookBarCore
import Testing

@Suite("Interface language")
struct InterfaceLanguageTests {
    private let shipped = ["en", "vi"]

    @Test("the picker offers Same as macOS first, then each shipped language")
    func options() {
        #expect(InterfaceLanguage.options(shipped: ["vi", "en", "vi"]) == [.system, .language("en"), .language("vi")])
    }

    @Test("a language stores itself as AppleLanguages; Same as macOS removes the key")
    func storedValues() {
        #expect(InterfaceLanguage.system.appleLanguages == nil)
        #expect(InterfaceLanguage.language("vi").appleLanguages == ["vi"])
    }

    @Test("the stored value maps back to the choice it stands for")
    func current() {
        #expect(InterfaceLanguage.current(appleLanguages: nil, shipped: shipped) == .system)
        #expect(InterfaceLanguage.current(appleLanguages: [], shipped: shipped) == .system)
        #expect(InterfaceLanguage.current(appleLanguages: ["vi"], shipped: shipped) == .language("vi"))
        #expect(InterfaceLanguage.current(appleLanguages: ["vi-VN", "en"], shipped: shipped) == .language("vi"))
        #expect(InterfaceLanguage.current(appleLanguages: ["fr"], shipped: shipped) == .system)
    }

    @Test("each language is named in that language")
    func nativeNames() {
        #expect(InterfaceLanguage.nativeName(of: "en") == "English")
        #expect(InterfaceLanguage.nativeName(of: "vi") == "Tiếng Việt")
    }
}
