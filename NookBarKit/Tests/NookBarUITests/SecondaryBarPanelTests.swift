import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// The secondary bar's window (BAR-01, BAR-04, BAR-10, BAR-12, BAR-17, R1, R11), laid out without being shown.
@MainActor
@Suite("Secondary bar panel")
struct SecondaryBarPanelTests {
    private func panel(reduceMotion: Bool = false) -> SecondaryBarPanel {
        SecondaryBarPanel(appIcon: { _ in nil }, reduceMotion: { reduceMotion }, isTagged: { _ in false })
    }

    private func views<View: NSView>(_ type: View.Type, in root: NSView?) -> [View] {
        guard let root else { return [] }
        return root.subviews.flatMap { view -> [View] in
            ((view as? View).map { [$0] } ?? []) + views(type, in: view)
        }
    }

    private func view(_ identifier: String, in panel: SecondaryBarPanel) -> NSView? {
        func find(_ view: NSView) -> NSView? {
            if view.accessibilityIdentifier() == identifier { return view }
            for child in view.subviews {
                if let found = find(child) { return found }
            }
            return nil
        }
        return panel.contentView.flatMap(find)
    }

    private let cells = [
        BarContent.Cell(key: BarFixture.key("h1"), appName: "H1", width: 22),
        BarContent.Cell(key: BarFixture.key("h2"), appName: "H2", width: 30),
        BarContent.Cell(key: BarFixture.key("x"), appName: "X", width: 24),
    ]

    @Test("a borderless, non-activating panel at the floating level that never becomes key or main (R1.a)")
    func panelKind() {
        let panel = panel()
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.styleMask.contains(.titled))
        #expect(panel.level == .floating)
        #expect(panel.level.rawValue == 3)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!panel.hidesOnDeactivate)
    }

    @Test("three members: the panel's size is their row's, under its item 34 pt from the top (R1, R1.d)")
    func layout() {
        let panel = panel()
        let anchor = BarAnchor(frame: ScreenRect(x: 1960, y: 1410, width: 40, height: 30), display: BarFixture.main)
        let frame = panel.layout(BarContent(cells: cells), anchor: anchor)
        #expect(frame == NSRect(x: 1900, y: 1366, width: 100, height: 40))
        #expect(views(SecondaryBarCell.self, in: panel.contentView).count == 3)
    }

    @Test("no member: the bar says there are no hidden items (R1.b)", .tags(.negative))
    func empty() {
        let panel = panel()
        _ = panel.layout(BarContent(cells: []), anchor: BarFixture.anchor)
        let label = view("secondary-bar.empty", in: panel) as? NSTextField
        #expect(label?.stringValue == "No hidden items")
    }

    @Test("an Accessibility notice offers Open Settings, which asks for Settings (R3.b)", .tags(.negative))
    func notice() throws {
        let panel = panel()
        var opened = 0
        panel.onOpenSettings = { opened += 1 }
        _ = panel.layout(BarContent(cells: cells, notice: .noAccessibility), anchor: BarFixture.anchor)
        let text = try #require(view("secondary-bar.notice", in: panel) as? NSTextField)
        #expect(text.stringValue == "NookBar needs Accessibility to click hidden items.")
        let button = try #require(view("secondary-bar.open-settings", in: panel) as? NSButton)
        button.performClick(nil)
        #expect(opened == 1)
        _ = panel.layout(BarContent(cells: cells, notice: .noRoom), anchor: BarFixture.anchor)
        #expect(view("secondary-bar.open-settings", in: panel) == nil)
    }

    @Test("a member's cell clicks it with the left button, and accepts the first mouse of a panel that is not key")
    func cellClick() throws {
        let panel = panel()
        var clicks: [ItemKey] = []
        panel.onClick = { key, _ in clicks.append(key) }
        _ = panel.layout(BarContent(cells: cells), anchor: BarFixture.anchor)
        let cell = try #require(views(SecondaryBarCell.self, in: panel.contentView).first)
        #expect(cell.acceptsFirstMouse(for: nil))
        cell.performClick(nil)
        #expect(clicks == [BarFixture.key("h1")])
    }

    @Test("R5.d: a click in another display's bar, or in the bar itself, closes no bar; one in Settings does")
    func clicksInOtherBars() {
        let one = panel()
        let other = panel()
        #expect(!SecondaryBarPanel.dismisses(forClickIn: other, from: one))
        #expect(!SecondaryBarPanel.dismisses(forClickIn: one, from: one))
        let settings = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        #expect(SecondaryBarPanel.dismisses(forClickIn: settings, from: one))
        #expect(SecondaryBarPanel.dismisses(forClickIn: nil, from: one))
    }

    @Test("the bar slides down 16 pt and fades in over 0.24 s (R11.a)")
    func motion() {
        let motion = SecondaryBarPanel.motion(reduceMotion: false)
        #expect(motion.offset == 16)
        #expect(motion.duration == 0.24)
    }

    @Test("with Reduce Motion the bar appears at once (R11.a)", .tags(.negative))
    func reduceMotion() {
        let motion = SecondaryBarPanel.motion(reduceMotion: true)
        #expect(motion.offset == 0)
        #expect(motion.duration == 0)
    }
}
