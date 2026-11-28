import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// The displays a test attaches and unplugs.
private final class FakeDisplays {
    var all: [ScreenRect]
    let main: ScreenRect

    init(_ all: [ScreenRect], main: ScreenRect) {
        self.all = all
        self.main = main
    }

    var frames: DisplayFrames {
        DisplayFrames(all: all, main: main)
    }
}

@Suite("Settings window")
struct SettingsWindowTests {
    private func controller(
        _ store: FakeSettingsStore = FakeSettingsStore(), displays: (@MainActor () -> DisplayFrames)? = nil
    ) -> (SettingsWindowController, SettingsModel) {
        _ = NSApplication.shared
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(),
            permissions: .fake(store: store),
            loginItem: .fake(),
            menuBar: .fake()
        )
        let controller = displays.map { SettingsWindowController(model: model, displays: $0) }
        return (controller ?? SettingsWindowController(model: model), model)
    }

    @Test("the window can be resized and opens at its default size, 760 by 540, no smaller than 600 by 400 (R2)")
    func resizable() {
        let window = controller().0.makeWindow()
        #expect(window.styleMask.contains(.resizable))
        #expect(SettingsWindowController.defaultSize == NSSize(width: 760, height: 540))
        #expect(window.contentLayoutRect.width >= 760)
        #expect(window.contentLayoutRect.height >= 500)
        #expect(window.contentMinSize == NSSize(width: 600, height: 400))
    }

    @Test("closing the window ends its opening, so Menu Bar asks for a reading again next time (R2.b of 11-19-001)")
    func closingEndsTheOpening() {
        let (controller, model) = controller()
        var told = 0
        model.onMenuBarShown = { told += 1 }
        model.select(.menuBar)
        model.windowVisibilityChanged(true)
        #expect(told == 1)
        let window = controller.makeWindow()
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
        model.windowVisibilityChanged(true)
        #expect(told == 2)
    }

    @Test("the window opens at the remembered frame")
    func remembersItsFrame() throws {
        let screen = try #require(NSScreen.main?.visibleFrame)
        let frame = ScreenRect(x: screen.minX + 40, y: screen.minY + 40, width: 720, height: 480)
        let store = FakeSettingsStore(
            NookBarSettings(settingsWindow: SettingsWindowState(section: .about, frame: frame)))
        let window = controller(store).0.makeWindow()
        #expect(window.frame == NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height))
    }

    @Test("a window made earlier opens on the main display once the display it was on is gone", .tags(.negative))
    func leavesAGoneDisplay() throws {
        let main = ScreenRect(try #require(NSScreen.main?.visibleFrame))
        let side = ScreenRect(x: main.maxX, y: main.minY, width: 1920, height: 1080)
        let saved = ScreenRect(x: main.maxX + 100, y: main.minY + 100, width: 700, height: 500)
        let store = FakeSettingsStore(
            NookBarSettings(settingsWindow: SettingsWindowState(section: .general, frame: saved)))
        let displays = FakeDisplays([main, side], main: main)
        let (controller, _) = controller(store, displays: { displays.frames })
        let first = controller.placedWindow()
        #expect(first.frame == NSRect(saved))
        displays.all = [main]
        let again = controller.placedWindow()
        #expect(again === first)
        // AppKit puts a window on whole points: with the built-in display alone, whose visible frame has an odd
        // height, the centre falls on half a point and the window lands half a point lower (2026-11-10).
        let centred = NSRect(x: main.midX - 350, y: main.midY - 250, width: 700, height: 500)
        #expect(again.frame.size == centred.size)
        #expect(abs(again.frame.minX - centred.minX) <= 0.5)
        #expect(abs(again.frame.minY - centred.minY) <= 0.5)
    }

    @Test(
        "SPEC-NOOKBAR-2026-11-26-001 R2: top workspace bar replaces the 11-item left sidebar List and Snapshots describes workspace + sub-sections"
    )
    func workspaceHeaderReplacesSidebarList() throws {
        let (controller, model) = controller()
        model.open(at: nil)
        let window = controller.makeWindow()
        window.contentView?.layoutSubtreeIfNeeded()
        // No NavigationSplitView sidebar NSTableView remains in the top-workspace layout.
        #expect(Self.table(in: window.contentView) == nil)
        // The header's buttons follow the selection: a workspace with one section draws no pills (r1-app-tests-5).
        model.select(.menuBar)
        #expect(
            model.workspaceButtons == [
                SettingsHeaderButton(target: .studio, isSelected: true),
                SettingsHeaderButton(target: .system, isSelected: false),
            ])
        #expect(model.sectionButtons.isEmpty)
        model.select(.about)
        #expect(
            model.workspaceButtons == [
                SettingsHeaderButton(target: .studio, isSelected: false),
                SettingsHeaderButton(target: .system, isSelected: true),
            ])
        #expect(
            model.sectionButtons == [
                SettingsHeaderButton(target: .general, isSelected: false),
                SettingsHeaderButton(target: .permissions, isSelected: false),
                SettingsHeaderButton(target: .about, isSelected: true),
            ])
        window.contentView?.layoutSubtreeIfNeeded()
        let lines = Snapshots.describe(window, settings: model).split(separator: "\n").map(String.init)
        #expect(lines.first == "window: NookBar Settings")
        #expect(lines.contains("workspace: Studio"))
        #expect(lines.contains("workspace: System (selected)"))
        #expect(lines.contains("section: General"))
        #expect(lines.contains("section: Permissions"))
        #expect(lines.contains("section: About (selected)"))
    }

    /// A key press as the window gets it.
    private static func key(_ characters: String, keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)!
    }

    @Test("R6.a, R6.b: ⌃Tab and ⌃⇧Tab move between the current workspace's sections, wrapping inside it")
    func controlTabMovesBetweenSections() {
        let store = FakeSettingsStore()
        let (controller, model) = controller(store)
        model.open(at: .general)
        let window = controller.makeWindow()
        #expect(window.performKeyEquivalent(with: Self.key("\t", keyCode: 48, .control)))
        #expect(model.selection == .permissions)
        #expect(window.performKeyEquivalent(with: Self.key("\t", keyCode: 48, .control)))
        #expect(model.selection == .about)
        // R6.b (neg): from the last section of System, ⌃Tab wraps to its first, and never leaves the workspace.
        #expect(window.performKeyEquivalent(with: Self.key("\t", keyCode: 48, .control)))
        #expect(model.selection == .general)
        #expect(model.workspace == .system)
        #expect(window.performKeyEquivalent(with: Self.key("\u{19}", keyCode: 48, [.control, .shift])))
        #expect(model.selection == .about)
        #expect(store.settings.settingsWindow.section == .about)
    }

    @Test("R6: ⌘1 to ⌘4 pick a workspace; a workspace with no section here takes no key", .tags(.negative))
    func commandDigitsPickWorkspaces() {
        let (controller, model) = controller()
        model.open(at: .about)
        let window = controller.makeWindow()
        #expect(window.performKeyEquivalent(with: Self.key("1", keyCode: 18, .command)))
        #expect(model.selection == .menuBar)
        #expect(window.performKeyEquivalent(with: Self.key("4", keyCode: 21, .command)))
        #expect(model.workspace == .system)
        // Look & Profiles has no section with this model.
        #expect(!window.performKeyEquivalent(with: Self.key("2", keyCode: 19, .command)))
        #expect(model.workspace == .system)
    }

    /// The first table view under `view`, if any: the workspace header draws none, as the old sidebar `List` did.
    private static func table(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        if let table = view as? NSTableView {
            return table
        }
        return view.subviews.lazy.compactMap { table(in: $0) }.first
    }
}
