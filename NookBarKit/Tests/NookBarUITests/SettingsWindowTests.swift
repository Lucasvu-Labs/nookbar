import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

@Suite("Settings window")
struct SettingsWindowTests {
    /// A grouped Form scrolls and has no height of its own: a window sized to it showed only the tab bar.
    @Test("the window opens tall enough to show the General pane")
    func showsTheGeneralPane() {
        _ = NSApplication.shared
        let model = LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"])
        let window = SettingsWindowController(language: model).makeWindow()
        #expect(window.contentLayoutRect.height >= 200)
        #expect(window.contentLayoutRect.width >= 400)
    }

    /// The PNG of `make snapshots` shows the tab bar without its label: only the window server draws the labels of
    /// Liquid Glass controls. The window's text lists them.
    @Test("the window's text names its General tab")
    func describesTheGeneralTab() {
        _ = NSApplication.shared
        let model = LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"])
        let window = SettingsWindowController(language: model).makeWindow()
        window.contentView?.layoutSubtreeIfNeeded()
        let lines = Snapshots.describe(window).split(separator: "\n")
        #expect(lines.first == "window: NookBar Settings")
        #expect(lines.contains("tab: General (selected)"))
    }
}
