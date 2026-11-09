import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Carbon's hotkeys for the tests: what is registered under each ID, statuses to refuse with, the enabled macOS
/// shortcuts, and a press as Carbon would deliver it.
@MainActor
final class FakeHotkeys: HotkeyRegistering {
    var registered: [UInt32: KeyCombo] = [:]
    var refuse: [KeyCombo: Int32] = [:]
    var system: [KeyCombo] = []
    var onPress: ((UInt32, Double) -> Void)?
    var now: Double = 1000

    func register(_ combo: KeyCombo, id: UInt32) -> Int32 {
        registered[id] = nil
        if let status = refuse[combo] {
            return status
        }
        registered[id] = combo
        return 0
    }

    func unregister(_ id: UInt32) {
        registered[id] = nil
    }

    func unregisterAll() {
        registered = [:]
    }

    func systemShortcuts() -> [KeyCombo] {
        system
    }

    /// A press of `combo` at `time`, as Carbon delivers it while the combination is registered.
    @discardableResult
    func press(_ combo: KeyCombo, at time: Double? = nil) -> Bool {
        guard let id = registered.first(where: { $0.value == combo })?.key else { return false }
        onPress?(id, time ?? now)
        return true
    }
}

@MainActor
@Suite("Shortcuts")
struct ShortcutsControllerTests {
    final class Rig {
        let settings: FakeSettingsStore
        let hotkeys = FakeHotkeys()
        let controller: ShortcutsController
        var performed: [ShortcutAction] = []
        var events: [ShortcutEvent] = []
        var icon: [Bool] = []

        init(_ change: (inout NookBarSettings) -> Void = { _ in }) {
            var stored = NookBarSettings.defaults
            change(&stored)
            settings = FakeSettingsStore(stored)
            controller = ShortcutsController(settings: settings, registrar: hotkeys)
            controller.perform = { [unowned self] action in self.performed.append(action) }
            controller.onEvent = { [unowned self] in self.events.append($0) }
            controller.onIconHiddenChange = { [unowned self] in self.icon.append($0) }
        }

        /// Waits for the presses' tasks.
        func settle(_ count: Int) async {
            for _ in 0..<200 where performed.count < count {
                await Task.yield()
            }
        }
    }

    private let controlOptionH = KeyCombo(keyCode: 4, modifiers: [.control, .option])
    private let controlOptionF = KeyCombo(keyCode: 3, modifiers: [.control, .option])
    private let controlOptionW = KeyCombo(keyCode: 13, modifiers: [.control, .option])

    @Test(
        "Focus Mode's shortcut and a profile's register, and their presses run Focus Mode and request it (R6.e, R8.a)")
    func focusModeAndProfile() async {
        let work = ProfileSample.workID
        let rig = Rig { settings in
            settings.shortcuts.set(self.controlOptionF, for: .focusMode)
            settings.shortcuts.set(self.controlOptionW, for: .profile(work))
        }
        rig.controller.start()
        #expect(rig.hotkeys.press(controlOptionF))
        #expect(rig.hotkeys.press(controlOptionW))
        await rig.settle(2)
        #expect(rig.performed == [.focusMode, .profile(work)])
        #expect(rig.controller.statuses[.profile(work)] == .registered)
        #expect(rig.controller.diagnostics.profileShortcuts == 1)
        #expect(rig.controller.diagnostics.actionsBound == 2)
    }

    @Test(
        "a deleted profile's shortcut goes with no warning, and none goes while profiles.json could not be read (R8.c, R8.e)",
        .tags(.negative))
    func pruneProfiles() {
        let work = ProfileSample.workID
        let rig = Rig { settings in settings.shortcuts.set(self.controlOptionW, for: .profile(work)) }
        rig.controller.start()
        rig.controller.pruneProfiles(keeping: [], profilesWereRead: false)
        #expect(rig.settings.settings.shortcuts.profiles.count == 1)
        rig.controller.pruneProfiles(keeping: [work], profilesWereRead: true)
        #expect(rig.settings.settings.shortcuts.profiles.count == 1)
        rig.controller.pruneProfiles(keeping: [], profilesWereRead: true)
        #expect(rig.settings.settings.shortcuts.profiles.isEmpty)
        #expect(rig.controller.statuses[.profile(work)] == nil)
        #expect(!rig.hotkeys.registered.values.contains(controlOptionW))
    }

    @Test("profile B may not take profile A's keys; the refusal names A (R8.d)", .tags(.negative))
    func profileDuplicate() {
        let rig = Rig { settings in settings.shortcuts.set(self.controlOptionW, for: .profile(ProfileSample.workID)) }
        rig.controller.start()
        rig.controller.beginRecording(.profile(ProfileSample.homeID))
        #expect(rig.controller.record(controlOptionW) == .taken(.profile(ProfileSample.workID)))
        #expect(rig.settings.settings.shortcuts.combo(for: .profile(ProfileSample.homeID)) == nil)
    }

    @Test("Quick Search's ⌘⇧Space is registered at launch and its press runs Quick Search (R1.a)")
    func quickSearchDefault() async {
        let rig = Rig()
        rig.controller.start()
        #expect(rig.hotkeys.registered.values.contains(.quickSearchDefault))
        #expect(rig.hotkeys.press(.quickSearchDefault))
        await rig.settle(1)
        #expect(rig.performed == [.quickSearch])
        #expect(rig.controller.statuses[.quickSearch] == .registered)
    }

    @Test("a cleared Quick Search shortcut registers nothing for ⌘⇧Space (R1.c)", .tags(.negative))
    func cleared() {
        let rig = Rig { $0.shortcuts.set(nil, for: .quickSearch) }
        rig.controller.start()
        #expect(rig.hotkeys.registered.isEmpty)
        #expect(!rig.hotkeys.press(.quickSearchDefault))
    }

    @Test("recording ⌃⌥H for Hidden saves, shows and registers it (R5.a)")
    func record() {
        let rig = Rig()
        rig.controller.start()
        rig.controller.beginRecording(.toggleHidden)
        #expect(rig.controller.record(controlOptionH) == nil)
        #expect(rig.controller.recording == nil)
        #expect(rig.settings.settings.shortcuts.combo(for: .toggleHidden) == controlOptionH)
        #expect(controlOptionH.text == "⌃⌥H")
        #expect(rig.hotkeys.registered.values.contains(controlOptionH))
        #expect(rig.controller.statuses[.toggleHidden] == .registered)
    }

    @Test("Escape keeps the old shortcut, Delete clears it (R5.b)")
    func escapeAndDelete() {
        let rig = Rig { $0.shortcuts.set(KeyCombo(keyCode: 4, modifiers: [.control, .option]), for: .toggleHidden) }
        rig.controller.start()
        rig.controller.beginRecording(.toggleHidden)
        rig.controller.cancelRecording()
        #expect(rig.settings.settings.shortcuts.combo(for: .toggleHidden) == controlOptionH)
        #expect(rig.hotkeys.registered.values.contains(controlOptionH))
        rig.controller.beginRecording(.toggleHidden)
        rig.controller.clearRecording()
        #expect(rig.settings.settings.shortcuts.combo(for: .toggleHidden) == nil)
        #expect(!rig.hotkeys.registered.values.contains(controlOptionH))
    }

    @Test("while recording, every shortcut is unregistered, so ⌘⇧Space reaches the recorder (R5.c)")
    func recordingSuspends() async {
        let rig = Rig()
        rig.controller.start()
        rig.controller.beginRecording(.secondaryBar)
        #expect(rig.hotkeys.registered.isEmpty)
        #expect(!rig.hotkeys.press(.quickSearchDefault))
        // ⌘⇧Space is Quick Search's: the recorder refuses it for Secondary Bar and goes on recording.
        #expect(rig.controller.record(.quickSearchDefault) == .taken(.quickSearch))
        #expect(rig.controller.recording == .secondaryBar)
        rig.controller.cancelRecording()
        #expect(rig.hotkeys.registered.values.contains(.quickSearchDefault))
        #expect(rig.performed.isEmpty)
    }

    @Test("⌥⇧K needs ⌘ or ⌃, ⌘Q is reserved, and a taken shortcut names its action (R5.d, R5.e)", .tags(.negative))
    func refusals() {
        let rig = Rig { $0.shortcuts.set(KeyCombo(keyCode: 4, modifiers: [.control, .option]), for: .quickSearch) }
        rig.controller.start()
        rig.controller.beginRecording(.secondaryBar)
        #expect(rig.controller.record(KeyCombo(keyCode: 40, modifiers: [.option, .shift])) == .needsCommandOrControl)
        #expect(rig.controller.record(KeyCombo(keyCode: 12, modifiers: [.command])) == .reserved)
        #expect(rig.controller.record(controlOptionH) == .taken(.quickSearch))
        #expect(rig.controller.refusal == RecordingRefusal(action: .secondaryBar, reason: .taken(.quickSearch)))
        #expect(rig.settings.settings.shortcuts.combo(for: .quickSearch) == controlOptionH)
        #expect(rig.settings.settings.shortcuts.combo(for: .secondaryBar) == nil)
    }

    @Test("of two stored equal shortcuts the first works and the second is a duplicate (R8.a)")
    func duplicate() {
        let rig = Rig {
            $0.shortcuts.set(KeyCombo(keyCode: 4, modifiers: [.control, .option]), for: .toggleHidden)
            $0.shortcuts.set(KeyCombo(keyCode: 4, modifiers: [.control, .option]), for: .secondaryBar)
        }
        rig.controller.start()
        #expect(rig.controller.statuses[.toggleHidden] == .registered)
        #expect(rig.controller.statuses[.secondaryBar] == .duplicate(of: .toggleHidden))
    }

    @Test("an enabled macOS shortcut with the same keys is noted and still registered (R8.c)")
    func sharedWithMacOS() {
        let rig = Rig { $0.shortcuts.set(KeyCombo(keyCode: 4, modifiers: [.control, .option]), for: .toggleHidden) }
        rig.hotkeys.system = [controlOptionH]
        rig.controller.start()
        #expect(rig.controller.statuses[.toggleHidden] == .sharedWithMacOS)
        #expect(rig.hotkeys.registered.values.contains(controlOptionH))
    }

    @Test(
        "one shortcut macOS refuses leaves the others registered, and the log names the action and code (R8.d, R9.b)",
        .tags(.negative))
    func refusedByMacOS() throws {
        let key = try #require(ItemKey(text: "com.vendor.app/Secret Name"))
        let itemCombo = KeyCombo(keyCode: 18, modifiers: [.control, .option])
        let rig = Rig { $0.shortcuts.set(itemCombo, for: .item(key)) }
        rig.hotkeys.refuse[itemCombo] = -9878
        rig.controller.start()
        #expect(rig.controller.statuses[.item(key)] == .refused(-9878))
        #expect(rig.hotkeys.registered.values.contains(.quickSearchDefault))
        let line = try #require(rig.events.last).logLine
        #expect(line.contains("item refused -9878"))
        #expect(!line.contains("Secret") && !line.contains("com.vendor"))
    }

    @Test("a stored ⌘Q is kept but not registered, as reserved (R8.e)", .tags(.negative))
    func storedReserved() {
        let rig = Rig { $0.shortcuts.set(KeyCombo(keyCode: 12, modifiers: [.command]), for: .quickSearch) }
        rig.controller.start()
        #expect(rig.controller.statuses[.quickSearch] == .notAllowed(.reserved))
        #expect(rig.hotkeys.registered.isEmpty)
        #expect(
            rig.settings.settings.shortcuts.combo(for: .quickSearch) == KeyCombo(keyCode: 12, modifiers: [.command]))
    }

    @Test("each press is timed from its event's time stamp to the action's end (R7)")
    func latency() async throws {
        let rig = Rig()
        rig.controller.start()
        rig.controller.perform = { [unowned rig] action in
            rig.performed.append(action)
            rig.hotkeys.now += 0.012
        }
        rig.hotkeys.press(.quickSearchDefault, at: rig.hotkeys.now)
        await rig.settle(1)
        let summary = try #require(rig.controller.latency(of: .quickSearch))
        #expect(abs(summary.p95 - 12) < 0.001)
        #expect(rig.controller.latencyLines().first?.hasPrefix("Shortcut latency: quick-search 1 presses") == true)
    }

    @Test("an action that takes 60 ms misses the budget (R7.c), and no press gives no line (R7.d)", .tags(.negative))
    func slowAndSilent() async throws {
        let rig = Rig()
        rig.controller.start()
        #expect(rig.controller.latencyLines().isEmpty)
        rig.controller.perform = { [unowned rig] action in
            rig.performed.append(action)
            rig.hotkeys.now += 0.060
        }
        rig.hotkeys.press(.quickSearchDefault, at: rig.hotkeys.now)
        await rig.settle(1)
        let summary = try #require(rig.controller.latency(of: .quickSearch))
        #expect(!summary.withinBudget)
    }

    @Test("hiding the icon needs a working shortcut for it, and shows the icon again when it goes (R11)")
    func iconHidden() {
        let rig = Rig()
        rig.controller.start()
        #expect(rig.controller.setIconHidden(true) == .noShortcut)
        #expect(!rig.controller.iconHidden)
        rig.controller.beginRecording(.hideIcon)
        rig.controller.record(KeyCombo(keyCode: 34, modifiers: [.control, .option]))
        #expect(rig.controller.setIconHidden(true) == nil)
        #expect(rig.controller.iconHidden)
        #expect(rig.icon == [true])
        rig.controller.clear(.hideIcon)
        #expect(!rig.controller.iconHidden)
        #expect(!rig.settings.settings.menuBar.iconHidden)
        #expect(rig.icon == [true, false])
    }

    @Test("an icon saved hidden shows when its shortcut fails to register at launch (R11.c)", .tags(.negative))
    func iconShortcutFails() {
        let combo = KeyCombo(keyCode: 34, modifiers: [.control, .option])
        let rig = Rig {
            $0.menuBar.iconHidden = true
            $0.shortcuts.set(combo, for: .hideIcon)
        }
        rig.hotkeys.refuse[combo] = -9878
        rig.controller.start()
        #expect(!rig.controller.iconHidden)
        #expect(rig.icon.isEmpty)
    }

    @Test("the hide-icon shortcut's press turns the icon off and on")
    func iconToggle() async {
        let combo = KeyCombo(keyCode: 34, modifiers: [.control, .option])
        let rig = Rig { $0.shortcuts.set(combo, for: .hideIcon) }
        rig.controller.perform = { [unowned rig] action in
            rig.performed.append(action)
            if action == .hideIcon {
                rig.controller.toggleIconHidden()
            }
        }
        rig.controller.start()
        rig.hotkeys.press(combo)
        await rig.settle(1)
        #expect(rig.controller.iconHidden)
    }

    #if DEBUG
        @Test("the bench's shortcut works in memory only: its press runs Hidden and nothing is saved (R7)")
        func benchBinding() async throws {
            let rig = Rig()
            rig.controller.start()
            let combo = KeyCombo(keyCode: 80, modifiers: [.command, .control, .option, .shift])
            let id = try #require(rig.controller.bindForBench(combo, to: .toggleHidden))
            #expect(rig.hotkeys.registered[id] == combo)
            #expect(rig.settings.settings == NookBarSettings.defaults)
            #expect(rig.hotkeys.press(combo))
            await rig.settle(1)
            #expect(rig.performed == [.toggleHidden])
            rig.controller.stop()
            #expect(rig.hotkeys.registered.isEmpty)
        }
    #endif

    @Test(
        "the icon's switch ends a recording first and decides on the registrations that follow (R11)",
        .tags(.negative))
    func iconSwitchEndsRecording() {
        let hide = KeyCombo(keyCode: 34, modifiers: [.control, .option])
        let rig = Rig { $0.shortcuts.set(hide, for: .hideIcon) }
        rig.controller.start()
        rig.controller.beginRecording(.toggleHidden)
        rig.hotkeys.refuse[hide] = -9878
        #expect(rig.controller.setIconHidden(true) == .noShortcut)
        #expect(rig.controller.recording == nil)
        #expect(!rig.controller.iconHidden)
    }

    @Test("Copy Diagnostics counts the shortcuts (R9.c)")
    func diagnostics() throws {
        let key = try #require(ItemKey(text: "com.vendor.app"))
        let rig = Rig {
            $0.shortcuts.set(KeyCombo(keyCode: 4, modifiers: [.control, .option]), for: .toggleHidden)
            $0.shortcuts.set(KeyCombo(keyCode: 18, modifiers: [.control, .option]), for: .item(key))
        }
        rig.controller.start()
        #expect(
            rig.controller.diagnostics.line
                == "Shortcuts: 2 of 6 actions bound, 1 item shortcuts, 0 profile shortcuts, 0 not registered; reveal: hover off, click off, scroll off; icon shown"
        )
    }
}
