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

    @Test("the window can be resized and opens at its default size, 680 by 460, no smaller than 600 by 400")
    func resizable() {
        let window = controller().0.makeWindow()
        #expect(window.styleMask.contains(.resizable))
        #expect(window.contentLayoutRect.width >= 680)
        #expect(window.contentLayoutRect.height >= 400)
        #expect(window.contentMinSize.width >= 600)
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
        "the window's sidebar has a row for General, Menu Bar, Permissions and About, General selected, and follows the selection"
    )
    func sidebar() throws {
        let (controller, model) = controller()
        model.open(at: nil)
        let window = controller.makeWindow()
        window.contentView?.layoutSubtreeIfNeeded()
        // SwiftUI draws the rows' labels itself; the table it draws them in shows how many there are and which is
        // selected.
        let rows = try #require(Self.table(in: window.contentView))
        #expect(rows.numberOfRows == 4)
        #expect(rows.selectedRow == 0)
        model.select(.about)
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(rows.selectedRow == 3)
        let lines = Snapshots.describe(window, sidebar: model).split(separator: "\n").map(String.init)
        #expect(lines.first == "window: NookBar Settings")
        #expect(lines.contains("sidebar: General"))
        #expect(lines.contains("sidebar: Menu Bar"))
        #expect(lines.contains("sidebar: Permissions"))
        #expect(lines.contains("sidebar: About (selected)"))
    }

    /// The first table view under `view`: the one SwiftUI's sidebar `List` draws its rows in.
    private static func table(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        if let table = view as? NSTableView {
            return table
        }
        return view.subviews.lazy.compactMap { table(in: $0) }.first
    }
}
