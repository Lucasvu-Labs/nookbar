import Foundation
import NookBarPlatform
import Testing

/// Every test writes to a suite of its own and removes it again, never to NookBar's real defaults.
@Suite("Language preference in NookBar's own defaults")
struct DefaultsLanguageStoreTests {
    private struct Fixture: ~Copyable {
        let suite = "nookbar-tests-\(UUID().uuidString)"
        let defaults: UserDefaults
        let store: DefaultsLanguageStore

        init() throws {
            defaults = try #require(UserDefaults(suiteName: suite))
            store = DefaultsLanguageStore(defaults: defaults, domain: suite)
        }

        var storedValue: Any? {
            defaults.persistentDomain(forName: suite)?[DefaultsLanguageStore.key]
        }

        deinit {
            defaults.removePersistentDomain(forName: suite)
        }
    }

    @Test("tests never touch NookBar's real domain")
    func testsUseTheirOwnDomain() throws {
        let fixture = try Fixture()
        #expect(fixture.store.domain != "com.lucasvu-labs.nookbar")
    }

    @Test("a new domain has no choice, although macOS keeps a global AppleLanguages")
    func newDomainHasNoChoice() throws {
        let fixture = try Fixture()
        #expect(fixture.store.appleLanguages == nil)
    }

    @Test("a chosen language is written to the domain")
    func choiceIsWritten() throws {
        let fixture = try Fixture()
        fixture.store.appleLanguages = ["vi"]
        #expect(fixture.store.appleLanguages == ["vi"])
        #expect(fixture.storedValue as? [String] == ["vi"])
    }

    @Test("Same as macOS removes the key")
    func systemRemovesTheKey() throws {
        let fixture = try Fixture()
        fixture.store.appleLanguages = ["vi"]
        fixture.store.appleLanguages = nil
        #expect(fixture.storedValue == nil)
        #expect(fixture.store.appleLanguages == nil)
    }
}
