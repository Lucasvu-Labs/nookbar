import AppKit
import NookBarCore
import NookBarPlatform
import Testing

/// HIDE-09 (R3 of SPEC-FURL-2026-11-10-001): each display's UUID, read without any permission.
@MainActor
@Suite("Display keys")
struct DisplayKeysTests {
    @Test("every display of this Mac has a UUID, the same each time it is read")
    func everyDisplayHasAKey() {
        for screen in NSScreen.screens {
            let key = DisplayKeys.key(of: screen)
            #expect(key != nil)
            #expect(key == DisplayKeys.key(of: screen))
            #expect(key?.uuid == key?.uuid.uppercased())
        }
    }

    @Test("two displays never share a key")
    func keysDiffer() {
        let keys = NSScreen.screens.compactMap(DisplayKeys.key(of:))
        #expect(Set(keys).count == keys.count)
    }

    @Test("a display number macOS does not know gives no key", .tags(.negative))
    func unknownDisplay() {
        #expect(DisplayKeys.key(ofDisplay: 0xFFFF_FFFE) == nil)
        #expect(DisplayKeys.key(ofDisplay: 99) == nil)
    }
}
