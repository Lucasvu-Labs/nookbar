import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// Settings › Shortcuts (R5, R6, R8, R11 of slice 7): the recorder's keys, what a row shows, and the sidebar.
@MainActor
@Suite("Shortcuts pane")
struct ShortcutsPaneTests {
    @Test("a key press with modifiers is a shortcut; Escape cancels and Delete clears without one (R5.a, R5.b)")
    func recorderKeys() {
        #expect(
            RecorderKey.from(keyCode: 4, flags: [.control, .option])
                == .combo(KeyCombo(keyCode: 4, modifiers: [.control, .option])))
        #expect(RecorderKey.from(keyCode: 53, flags: []) == .cancel)
        #expect(RecorderKey.from(keyCode: 51, flags: []) == .clear)
        #expect(RecorderKey.from(keyCode: 117, flags: []) == .clear)
        // With a modifier, Escape and Delete are shortcuts to check like any other.
        #expect(
            RecorderKey.from(keyCode: 53, flags: [.command, .option])
                == .combo(KeyCombo(keyCode: 53, modifiers: [.command, .option])))
        #expect(
            RecorderKey.from(keyCode: 40, flags: [.option, .shift, .capsLock])
                == .combo(KeyCombo(keyCode: 40, modifiers: [.option, .shift])))
    }

    @Test("Space shows in the interface's words, other keys as on the keyboard (R5.a)")
    func display() {
        #expect(KeyCombo.quickSearchDefault.displayText == "⇧⌘" + String(localized: "Space", bundle: .module))
        #expect(KeyCombo(keyCode: 4, modifiers: [.control, .option]).displayText == "⌃⌥H")
    }

    @Test("a refusal and a shortcut that does not work say why, naming the other action (R5.d, R5.e, R8)")
    func notes() {
        #expect(ShortcutRefusal.taken(.quickSearch).text.contains(ShortcutAction.quickSearch.title))
        #expect(!ShortcutRefusal.needsCommandOrControl.text.isEmpty)
        #expect(ShortcutStatus.registered.note == nil)
        #expect(ShortcutStatus.duplicate(of: .toggleHidden).note?.contains(ShortcutAction.toggleHidden.title) == true)
        #expect(ShortcutStatus.refused(-9878).note?.contains("-9878") == true)
        #expect(ShortcutStatus.sharedWithMacOS.note != nil)
        #expect(ShortcutStatus.notAllowed(.reserved).note?.contains(ShortcutRefusal.reserved.text) == true)
    }

    @Test("keys an item holds name that item, in a refusal and in a row's note (R5.e)", .tags(.negative))
    func itemNamed() throws {
        let key = try #require(ItemKey(text: "com.example.weather"))
        let name: (ItemKey) -> String = { _ in "Example Weather" }
        #expect(ShortcutRefusal.taken(.item(key)).text(itemName: name).contains("Example Weather"))
        #expect(ShortcutStatus.duplicate(of: .item(key)).note(itemName: name)?.contains("Example Weather") == true)
    }

    @Test("closing or covering Settings ends a recording and registers the shortcuts again (R5)", .tags(.negative))
    func windowEndsRecording() {
        let store = FakeSettingsStore()
        let hotkeys = FakeHotkeys()
        let shortcuts = ShortcutsController(settings: store, registrar: hotkeys)
        shortcuts.start()
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(), shortcuts: shortcuts
        )
        model.windowVisibilityChanged(true)
        shortcuts.beginRecording(.toggleHidden)
        #expect(hotkeys.registered.isEmpty)
        model.windowVisibilityChanged(false)
        #expect(shortcuts.recording == nil)
        #expect(Set(hotkeys.registered.values) == [.quickSearchDefault])
    }

    @Test("once a recording ended elsewhere, the recorder lets keys through and stops (R5)", .tags(.negative))
    func recorderLetsGo() {
        let monitor = RecorderMonitor()
        var recording = true
        var keys: [RecorderKey] = []
        monitor.start(while: { recording }) { keys.append($0) }
        defer { monitor.stop() }
        #expect(monitor.take(keyCode: 4, flags: [.control, .option]))
        recording = false
        #expect(!monitor.take(keyCode: 4, flags: [.control, .option]))
        #expect(keys == [.combo(KeyCombo(keyCode: 4, modifiers: [.control, .option]))])
        #expect(!monitor.isRunning)
    }

    @Test("with shortcuts, the sidebar lists Shortcuts between Secondary Bar and Widgets (SETT-01)")
    func sidebar() {
        let store = FakeSettingsStore()
        let rig = SecondaryBarControllerTests.Rig()
        let own = OwnItemsController(
            store: FakeOwnItemsStore(), makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let shortcuts = ShortcutsController(settings: store, registrar: FakeHotkeys())
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(),
            secondaryBar: rig.controller, ownItems: own, shortcuts: shortcuts)
        #expect(model.sections == [.general, .menuBar, .secondaryBar, .shortcuts, .widgets, .permissions, .about])
    }

    @Test("Reset All Settings brings Quick Search's ⌘⇧Space back and clears the others", .tags(.negative))
    func reset() {
        var stored = NookBarSettings.defaults
        stored.shortcuts.set(nil, for: .quickSearch)
        stored.shortcuts.set(KeyCombo(keyCode: 4, modifiers: [.control, .option]), for: .toggleHidden)
        let store = FakeSettingsStore(stored)
        let hotkeys = FakeHotkeys()
        let shortcuts = ShortcutsController(settings: store, registrar: hotkeys)
        shortcuts.start()
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake(), shortcuts: shortcuts
        )
        model.confirmReset()
        #expect(store.settings.shortcuts.combo(for: .quickSearch) == .quickSearchDefault)
        #expect(store.settings.shortcuts.combo(for: .toggleHidden) == nil)
        #expect(Set(hotkeys.registered.values) == [.quickSearchDefault])
    }

    @Test("SPEC-003 R4: ShortcutsPane passes appIcon to item ShortcutRows")
    func itemRowsReceiveAppIcon() {
        let icon = NSImage(size: NSSize(width: 16, height: 16))
        let store = FakeSettingsStore()
        let shortcuts = ShortcutsController(settings: store, registrar: FakeHotkeys())
        let pane = ShortcutsPane(shortcuts: shortcuts, appIcon: { $0 == "com.example.weather" ? icon : nil })
        #expect(pane.appIcon("com.example.weather") === icon)
        #expect(pane.appIcon("com.example.other") == nil)
    }
}
