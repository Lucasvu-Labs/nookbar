import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// Quick Search's window (R1, R3): a non-activating panel that becomes key, and the keys of its field.
@MainActor
@Suite("Quick Search panel")
struct QuickSearchPanelTests {
    @Test("the panel is a borderless non-activating panel at the floating level that becomes key, on every Space (R1)")
    func panel() {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.level == .floating)
        #expect(panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!panel.hidesOnDeactivate)
    }

    @Test("its frame is 560 pt wide, centred, its top 20 % of the display's height below the top (R1)")
    func frame() {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        panel.present(QuickSearchContent(), on: display)
        defer { panel.dismiss() }
        let frame = panel.frame
        #expect(frame.width == 560)
        #expect(frame.midX == 1280)
        #expect(abs(frame.maxY - 1152) < 0.5)
    }

    @Test("↑ ↓ move, Return clicks left, ⌥Return right, Escape closes (R3)")
    func keys() {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        var moves: [Int] = []
        var clicks: [ClickButton] = []
        var closed: [QuickSearchController.CloseReason] = []
        panel.onMove = { moves.append($0) }
        panel.onActivate = { clicks.append($0) }
        panel.onDismissRequest = { closed.append($0) }
        #expect(panel.handle(#selector(NSResponder.moveDown(_:)), composing: false))
        #expect(panel.handle(#selector(NSResponder.moveUp(_:)), composing: false))
        #expect(panel.handle(#selector(NSResponder.insertNewline(_:)), composing: false))
        #expect(panel.handle(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), composing: false))
        #expect(panel.handle(#selector(NSResponder.cancelOperation(_:)), composing: false))
        #expect(moves == [1, -1])
        #expect(clicks == [.left, .right])
        #expect(closed == [.escape])
        #expect(!panel.handle(#selector(NSResponder.deleteBackward(_:)), composing: false))
    }

    @Test("while an input method composes, Return and the arrows are the input method's (R3.e)", .tags(.negative))
    func composing() {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        var clicks: [ClickButton] = []
        var moves: [Int] = []
        panel.onActivate = { clicks.append($0) }
        panel.onMove = { moves.append($0) }
        #expect(!panel.handle(#selector(NSResponder.insertNewline(_:)), composing: true))
        #expect(!panel.handle(#selector(NSResponder.moveDown(_:)), composing: true))
        #expect(clicks.isEmpty)
        #expect(moves.isEmpty)
        // A real field editor with marked text says it composes.
        let editor = NSTextView()
        editor.setMarkedText(
            "vie", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: 0, length: 0))
        #expect(editor.hasMarkedText())
        #expect(!panel.control(panel.field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(clicks.isEmpty)
    }

    @Test("typing goes on where it was: showing the ranked rows again never selects the query (R2)", .tags(.negative))
    func typingKeepsTheCaret() throws {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        defer { panel.dismiss() }
        panel.present(QuickSearchContent(), on: display)
        let editor = try #require(panel.field.currentEditor())
        editor.insertText("ab")
        #expect(editor.selectedRange == NSRange(location: 2, length: 0))
        // The controller ranks the rows for "ab" and shows them: the caret stays after "ab".
        panel.present(QuickSearchContent(query: "ab"), on: display)
        #expect(panel.field.currentEditor()?.selectedRange == NSRange(location: 2, length: 0))
        #expect(panel.field.stringValue == "ab")
    }

    @Test("closing the panel drops the query from its field (INV4)", .tags(.negative))
    func dismissForgets() {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        panel.present(QuickSearchContent(query: "secret"), on: display)
        panel.dismiss()
        #expect(panel.field.stringValue.isEmpty)
        #expect(panel.field.currentEditor() == nil)
    }

    @Test("the line above the rows says why there are none (R2.d, R4.d)")
    func messages() {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        panel.present(QuickSearchContent(query: "xyz"), on: display)
        #expect(panel.messageText == String(localized: "No matching items", bundle: .module))
        panel.present(QuickSearchContent(notice: .noAccessibility), on: display)
        #expect(panel.messageText?.contains("Accessibility") == true)
        panel.dismiss()
    }
}
