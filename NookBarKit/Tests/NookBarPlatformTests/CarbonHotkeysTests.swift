import Carbon.HIToolbox
import NookBarCore
import NookBarPlatform
import Testing

/// The Carbon adapter of NookBar's global shortcuts (SEARCH-01, SEARCH-10, R1.d, R8.b). It registers one combination no
/// one presses, ⌃⌥⇧⌘F19, and unregisters it at once; a hotkey needs no permission and posts no event.
@MainActor
@Suite("Carbon hotkeys", .serialized)
struct CarbonHotkeysTests {
    private let rare = KeyCombo(keyCode: 80, modifiers: [.command, .control, .option, .shift])

    @Test("shortcuts are registered without the exclusive option (R1.d)")
    func shared() {
        #expect(CarbonHotkeys.options == OptionBits(kEventHotKeyNoOptions))
        #expect(CarbonHotkeys.signature == 0x4E4F_4F4B)
    }

    @Test("the same keys twice in one process: the second is refused with eventHotKeyExistsErr (R8.b)")
    func sameKeysTwice() {
        let hotkeys = CarbonHotkeys()
        defer { hotkeys.unregisterAll() }
        #expect(hotkeys.register(rare, id: 1) == 0)
        #expect(hotkeys.register(rare, id: 2) == Int32(eventHotKeyExistsErr))
    }

    @Test("unregistering frees the keys, and registering an ID again replaces its keys", .tags(.negative))
    func unregisterFrees() {
        let hotkeys = CarbonHotkeys()
        defer { hotkeys.unregisterAll() }
        #expect(hotkeys.register(rare, id: 1) == 0)
        hotkeys.unregister(1)
        #expect(hotkeys.register(rare, id: 2) == 0)
        // ID 2 again, the same keys: its old registration goes first, so this is no clash.
        #expect(hotkeys.register(rare, id: 2) == 0)
    }

    @Test("an adapter that goes away removes its handler and frees its keys", .tags(.negative))
    func goesAway() {
        do {
            let gone = CarbonHotkeys()
            #expect(gone.register(rare, id: 1) == 0)
        }
        let next = CarbonHotkeys()
        defer { next.unregisterAll() }
        #expect(next.register(rare, id: 1) == 0)
    }

    @Test("the event clock runs")
    func clock() {
        let hotkeys = CarbonHotkeys()
        #expect(hotkeys.now > 0)
    }
}
