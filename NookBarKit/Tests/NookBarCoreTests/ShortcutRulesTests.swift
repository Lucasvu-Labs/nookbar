import Foundation
import NookBarCore
import Testing

@Suite("Key combos")
struct KeyComboTests {
    @Test("a shortcut shows its modifiers as ⌃⌥⇧⌘ and its key as on a US keyboard (R5.a, Q15)")
    func text() {
        #expect(KeyCombo(keyCode: 4, modifiers: [.option, .control]).text == "⌃⌥H")
        #expect(KeyCombo.quickSearchDefault.text == "⇧⌘Space")
        #expect(KeyCombo(keyCode: 18, modifiers: [.control, .option]).text == "⌃⌥1")
        #expect(KeyCombo(keyCode: 46, modifiers: [.control, .option]).text == "⌃⌥M")
        #expect(KeyCombo(keyCode: 80, modifiers: [.command, .control, .option, .shift]).text == "⌃⌥⇧⌘F19")
        #expect(KeyCombo(keyCode: 126, modifiers: [.command]).text == "⌘↑")
    }

    @Test("a key NookBar does not name shows its code", .tags(.negative))
    func unnamedKey() {
        #expect(KeyCombo(keyCode: 82, modifiers: [.control]).text == "⌃#82")
    }

    @Test("the modifiers carry Carbon's bits")
    func carbonBits() {
        #expect(KeyModifiers.command.rawValue == 256)
        #expect(KeyModifiers.shift.rawValue == 512)
        #expect(KeyModifiers.option.rawValue == 2048)
        #expect(KeyModifiers.control.rawValue == 4096)
        #expect(KeyCombo.quickSearchDefault.keyCode == 49)
    }

    @Test("an unknown modifier's name reads as nothing", .tags(.negative))
    func unknownModifier() {
        #expect(KeyModifiers(names: ["command", "hyper"]) == nil)
        #expect(KeyModifiers(names: ["shift", "command"]) == [.command, .shift])
    }
}

@Suite("Shortcut rules")
struct ShortcutRulesTests {
    private let bindings = ShortcutBindings()

    @Test("⌃⌥H for Toggle Hidden passes (R5.a)")
    func passes() {
        let combo = KeyCombo(keyCode: 4, modifiers: [.control, .option])
        #expect(ShortcutRules.refusal(of: combo, for: .toggleHidden, among: bindings) == nil)
    }

    @Test("⌥⇧K has neither ⌘ nor ⌃ (R5.d)", .tags(.negative))
    func needsCommandOrControl() {
        let combo = KeyCombo(keyCode: 40, modifiers: [.option, .shift])
        #expect(ShortcutRules.refusal(of: combo, for: .toggleHidden, among: bindings) == .needsCommandOrControl)
        #expect(
            ShortcutRules.refusal(of: KeyCombo(keyCode: 40, modifiers: []), for: .toggleHidden, among: bindings)
                == .needsCommandOrControl)
    }

    @Test("⌘Q, ⌘K and the ten reserved shortcuts are refused (R5.d)", .tags(.negative))
    func reserved() {
        #expect(
            ShortcutRules.refusal(of: KeyCombo(keyCode: 12, modifiers: [.command]), for: .secondaryBar, among: bindings)
                == .reserved)
        #expect(
            ShortcutRules.refusal(of: KeyCombo(keyCode: 40, modifiers: [.command]), for: .secondaryBar, among: bindings)
                == .reserved)
        #expect(ShortcutRules.reserved.count == 10)
        for combo in ShortcutRules.reserved {
            #expect(ShortcutRules.refusal(of: combo, for: .secondaryBar, among: bindings) == .reserved, "\(combo.text)")
        }
        #expect(ShortcutRules.reserved.contains(KeyCombo(keyCode: 20, modifiers: [.command, .shift])))
        #expect(ShortcutRules.reserved.contains(KeyCombo(keyCode: 53, modifiers: [.command, .option])))
    }

    @Test("keys another action has are refused with its name, and its shortcut stays (R5.e)", .tags(.negative))
    func taken() {
        var bindings = ShortcutBindings()
        let combo = KeyCombo(keyCode: 4, modifiers: [.control, .option])
        bindings.set(combo, for: .quickSearch)
        #expect(ShortcutRules.refusal(of: combo, for: .secondaryBar, among: bindings) == .taken(.quickSearch))
        #expect(bindings.combo(for: .quickSearch) == combo)
        // The same action may keep its own keys.
        #expect(ShortcutRules.refusal(of: combo, for: .quickSearch, among: bindings) == nil)
    }

    @Test("an item's keys are taken from an action, and an action's from an item")
    func itemTaken() throws {
        var bindings = ShortcutBindings()
        let key = try #require(ItemKey(text: "com.vendor.app/Name"))
        let combo = KeyCombo(keyCode: 18, modifiers: [.control, .option])
        bindings.set(combo, for: .item(key))
        #expect(ShortcutRules.refusal(of: combo, for: .toggleHidden, among: bindings) == .taken(.item(key)))
    }
}

@Suite("Shortcut bindings")
struct ShortcutBindingsTests {
    private func decode(_ json: String) throws -> ShortcutBindings {
        try JSONDecoder().decode(ShortcutBindings.self, from: Data(json.utf8))
    }

    @Test("Quick Search has ⌘⇧Space by default and nothing else has a shortcut (SEARCH-01)")
    func defaults() throws {
        let bindings = try decode("{}")
        #expect(bindings.combo(for: .quickSearch) == .quickSearchDefault)
        #expect(bindings.combo(for: .toggleHidden) == nil)
        #expect(bindings.all.count == 1)
    }

    @Test("null keeps a shortcut the user cleared (R1.c)", .tags(.negative))
    func cleared() throws {
        let bindings = try decode(#"{"quickSearch": null}"#)
        #expect(bindings.combo(for: .quickSearch) == nil)
        let data = try JSONEncoder().encode(bindings)
        #expect(try JSONDecoder().decode(ShortcutBindings.self, from: data).combo(for: .quickSearch) == nil)
    }

    @Test("an unreadable key code or modifier reads as the default (R5.g)", .tags(.negative))
    func unreadable() throws {
        #expect(
            try decode(#"{"quickSearch": {"keyCode": "x", "modifiers": ["command"]}}"#).combo(for: .quickSearch)
                == .quickSearchDefault)
        #expect(
            try decode(#"{"quickSearch": {"keyCode": 4, "modifiers": ["command", "hyper"]}}"#).combo(for: .quickSearch)
                == .quickSearchDefault)
        #expect(
            try decode(#"{"toggleHidden": {"keyCode": 400, "modifiers": ["control"]}}"#).combo(for: .toggleHidden)
                == nil)
    }

    @Test("items keep their stable key and order, an unreadable entry is dropped, unknown fields stay")
    func roundTrip() throws {
        let json = #"""
            {"toggleHidden": {"keyCode": 4, "modifiers": ["control", "option"]},
             "items": [{"key": "com.vendor.app/Name", "keyCode": 18, "modifiers": ["option", "control"]},
                       {"key": 5, "keyCode": 19, "modifiers": ["control"]},
                       {"key": "com.other.app", "keyCode": 19, "modifiers": ["control"]}],
             "focusMode": {"keyCode": 3, "modifiers": ["control"]}, "navigation": {"keyCode": 45, "modifiers": ["control"]}}
            """#
        let bindings = try decode(json)
        #expect(bindings.combo(for: .toggleHidden) == KeyCombo(keyCode: 4, modifiers: [.control, .option]))
        #expect(bindings.items.map(\.key.text) == ["com.vendor.app/Name", "com.other.app"])
        #expect(bindings.combo(for: .focusMode) == KeyCombo(keyCode: 3, modifiers: [.control]))
        #expect(bindings.otherFields["focusMode"] == nil)
        #expect(bindings.otherFields["navigation"] != nil)
        let again = try JSONDecoder().decode(ShortcutBindings.self, from: JSONEncoder().encode(bindings))
        #expect(again == bindings)
    }

    @Test(
        "Focus Mode is the sixth action, Navigate the Menu Bar the seventh, and profiles keep their shortcuts by ID (R6, R8)"
    )
    func profilesAndFocusMode() throws {
        #expect(
            ShortcutAction.actions == [
                .toggleHidden, .toggleAlwaysHidden, .secondaryBar, .quickSearch, .hideIcon, .focusMode, .navigate,
            ])
        #expect(ShortcutAction.focusMode.logName == "focus-mode")
        let json = #"""
            {"profiles": [{"profile": "00000000-0000-0000-0000-000000000007", "keyCode": 13, "modifiers": ["control", "option"]},
                          {"profile": "not an id", "keyCode": 14, "modifiers": ["control"]},
                          {"profile": "00000000-0000-0000-0000-000000000008", "keyCode": 200, "modifiers": ["control"]}]}
            """#
        let bindings = try decode(json)
        let work = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000007"))
        #expect(bindings.profiles.map(\.id) == [work])
        #expect(bindings.combo(for: .profile(work)) == KeyCombo(keyCode: 13, modifiers: [.control, .option]))
        #expect(ShortcutAction.profile(work).logName == "profile")
        let written = try JSONEncoder().encode(bindings)
        let object = try #require(try JSONSerialization.jsonObject(with: written) as? NSDictionary)
        let first = try #require((object["profiles"] as? [NSDictionary])?.first)
        #expect(first["profile"] as? String == work.uuidString)
        #expect(try JSONDecoder().decode(ShortcutBindings.self, from: written) == bindings)
        var cleared = bindings
        cleared.set(nil, for: .profile(work))
        #expect(cleared.profiles.isEmpty)
        var pruned = bindings
        pruned.removeProfiles(notIn: [])
        #expect(pruned.profiles.isEmpty)
    }

    @Test("of equal shortcuts the six actions come first, then profiles, then items (R8)")
    func duplicateOrder() throws {
        var bindings = ShortcutBindings()
        let combo = KeyCombo(keyCode: 13, modifiers: [.control, .option])
        let key = try #require(ItemKey(text: "com.vendor.app/Name"))
        let work = UUID()
        bindings.set(combo, for: .item(key))
        bindings.set(combo, for: .profile(work))
        bindings.set(combo, for: .focusMode)
        #expect(bindings.duplicates == [.profile(work): .focusMode, .item(key): .focusMode])
        bindings.set(nil, for: .focusMode)
        #expect(bindings.duplicates == [.item(key): .profile(work)])
    }

    @Test("of two equal shortcuts the first in Settings' order works (R8.a)")
    func duplicates() throws {
        var bindings = ShortcutBindings()
        let combo = KeyCombo(keyCode: 4, modifiers: [.control, .option])
        bindings.set(combo, for: .toggleHidden)
        bindings.set(combo, for: .secondaryBar)
        let key = try #require(ItemKey(text: "com.vendor.app/Name"))
        bindings.set(combo, for: .item(key))
        #expect(bindings.duplicates == [.secondaryBar: .toggleHidden, .item(key): .toggleHidden])
    }

    @Test("clearing an item's shortcut removes its entry")
    func clearItem() throws {
        var bindings = ShortcutBindings()
        let key = try #require(ItemKey(text: "com.vendor.app/Name"))
        bindings.set(KeyCombo(keyCode: 18, modifiers: [.control]), for: .item(key))
        bindings.set(nil, for: .item(key))
        #expect(bindings.items.isEmpty)
    }

    @Test("the log names an item's shortcut `item`, never its key (R9.b)", .tags(.negative))
    func logName() throws {
        let key = try #require(ItemKey(text: "com.vendor.app/Secret Name"))
        #expect(ShortcutAction.item(key).logName == "item")
        #expect(ShortcutAction.quickSearch.logName == "quick-search")
        #expect(ShortcutStatus.refused(-9878).logName == "refused -9878")
    }

    @Test("Copy Diagnostics' line counts shortcuts and names the reveal settings (R9.c)")
    func diagnostics() {
        let line = ShortcutDiagnostics(
            actionsBound: 2, itemShortcuts: 1, profileShortcuts: 1, notRegistered: 0, hover: false, click: false,
            scroll: false, iconHidden: false
        ).line
        #expect(
            line
                == "Shortcuts: 2 of 7 actions bound, 1 item shortcuts, 1 profile shortcuts, 0 not registered; reveal: hover off, click off, scroll off; icon shown"
        )
    }
}
