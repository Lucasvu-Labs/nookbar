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

    @Test("left and right arrows move selection only when the search field is empty (SPEC-005 R8)")
    func navigationArrowsRequireEmptyQuery() {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        defer { panel.dismiss() }
        var moves: [Int] = []
        panel.onMove = { moves.append($0) }

        panel.present(QuickSearchContent(query: "", navigation: true), on: display)
        #expect(panel.handle(#selector(NSResponder.moveRight(_:)), composing: false))
        #expect(moves == [1])

        panel.present(QuickSearchContent(query: "wi", navigation: true), on: display)
        #expect(!panel.handle(#selector(NSResponder.moveLeft(_:)), composing: false))
        #expect(!panel.handle(#selector(NSResponder.moveRight(_:)), composing: false))
        #expect(moves == [1])
    }

    @Test(
        "row keeps contrasting backing behind transparent light glyph when panel is in Aqua appearance (SPEC-001 R3.b)")
    func rowContrastInLightAppearance() throws {
        let lightPicture = ItemPicture(
            png: Data(), pixelWidth: 44, pixelHeight: 48, pointWidth: 22, hasTransparentBackground: true,
            glyphsAreLight: true)
        let row = QuickSearchContent.Row(
            key: BarFixture.key("h1"), name: "Sensor Monitor", appName: "Sensor Monitor", zone: .visible, shortcut: nil,
            picture: lightPicture)
        let view = QuickSearchRowView(row, appIcon: { _ in nil })
        view.appearance = NSAppearance(named: .aqua)
        view.viewDidChangeEffectiveAppearance()
        let iconView = try #require(view.imageView)
        #expect(iconView.layer?.backgroundColor != nil)

        view.appearance = NSAppearance(named: .darkAqua)
        view.viewDidChangeEffectiveAppearance()
        #expect(iconView.layer?.backgroundColor == nil)
    }

    @Test(
        "wide Retina capture scales down to fit Quick Search 20×20 slot without mutating cache (SPEC-006 R1.b)",
        .tags(.negative))
    func widePictureFitsQuickSearchIconSlot() throws {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 166, pixelsHigh: 44, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let png = try #require(rep.representation(using: .png, properties: [:]))
        let cached = try #require(WellPictureImageCache.shared.image(for: png))
        let originalCacheSize = cached.size

        let widePicture = ItemPicture(
            png: png, pixelWidth: 166, pixelHeight: 44, pointWidth: 83, pointScale: 2.0,
            hasTransparentBackground: true, glyphsAreLight: true)
        let row = QuickSearchContent.Row(
            key: BarFixture.key("stats"), name: "Stats", appName: "Stats", zone: .visible, shortcut: nil,
            picture: widePicture)
        let view = QuickSearchRowView(row, appIcon: { _ in nil })
        let iconView = try #require(view.imageView)
        let imageSize = try #require(iconView.image?.size)
        #expect(imageSize.width <= 20)
        #expect(imageSize.height <= 20)
        #expect(cached.size == originalCacheSize)
    }

    @Test(
        "SPEC-003 R4.a: QuickSearchPanel uses NSGlassEffectView with 14 pt cornerRadius and hosts subviews in contentView"
    )
    func usesGlassEffectBackdrop() throws {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        panel.fill(QuickSearchContent(query: "wi"), on: display)
        let glass = try #require(panel.contentView as? NSGlassEffectView)
        #expect(glass.style == .regular)
        #expect(glass.cornerRadius == 14)
        let container = try #require(glass.contentView)
        #expect(panel.field.isDescendant(of: container))
        #expect(panel.frame.width == 560)
    }

    @Test("reopening with unchanged rows reuses row views and cached app icons for sub-40ms latency (SEARCH-08)")
    func reusesUnchangedRowsAndAppIcons() throws {
        var iconLookups = 0
        let sampleIcon = NSImage(size: NSSize(width: 16, height: 16))
        let panel = QuickSearchPanel(appIcon: { _ in
            iconLookups += 1
            return sampleIcon
        })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        let rows = [
            QuickSearchContent.Row(
                key: BarFixture.key("one"), name: "One", appName: "One", zone: .visible, shortcut: nil, picture: nil)
        ]
        defer { panel.dismiss() }

        panel.present(QuickSearchContent(rows: rows, selection: 0), on: display)
        let firstView = try #require(panel.list.table.view(atColumn: 0, row: 0, makeIfNecessary: false))
        #expect(iconLookups == 1)

        panel.dismiss()
        panel.present(QuickSearchContent(rows: rows, selection: 0), on: display)
        let secondView = try #require(panel.list.table.view(atColumn: 0, row: 0, makeIfNecessary: false))
        #expect(iconLookups == 1)
        #expect(firstView === secondView)
        #expect(panel.field.backgroundColor == .clear)
        #expect((panel.field.currentEditor() as? NSTextView)?.drawsBackground == false)
        #expect(panel.searchIcon.isDescendant(of: try #require(panel.glassView.contentView)))
    }

    @Test(
        "U2: ordering front without key does not start an inactive field-editor selection, and present places caret at end",
        .tags(.negative))
    func doesNotAutoSelectQueryOnOrderFrontOrPresent() throws {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        defer { panel.dismiss() }

        panel.fill(QuickSearchContent(query: "ex"), on: display)
        panel.orderFrontRegardless()
        #expect(panel.field.currentEditor() == nil)
        panel.orderOut(nil)

        panel.present(QuickSearchContent(query: "ex"), on: display)
        let editor = try #require(panel.field.currentEditor())
        #expect(editor.selectedRange == NSRange(location: 2, length: 0))
    }

    @Test(
        "R4.a: Spotlight layout renders inset rounded row selection, app subtitle, zone/shortcut badges, and action footer"
    )
    func spotlightRowBadgesAndFooter() throws {
        let panel = QuickSearchPanel(appIcon: { _ in NSImage(size: NSSize(width: 16, height: 16)) })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        let rows = [
            QuickSearchContent.Row(
                key: BarFixture.key("tools"), name: "Example Tools", appName: "Example Tools", zone: .alwaysHidden,
                shortcut: nil, picture: nil),
            QuickSearchContent.Row(
                key: BarFixture.key("cpu"), name: "CPU", appName: "Example Stats", zone: .hidden, shortcut: "⌃⌥C",
                picture: nil),
            QuickSearchContent.Row(
                key: BarFixture.key("music"), name: "Music", appName: "Music", zone: .visible, shortcut: nil,
                picture: nil),
        ]
        panel.fill(QuickSearchContent(query: "", rows: rows, selection: 2), on: display)
        #expect(QuickSearchPanel.fieldHeight == 54)
        #expect(QuickSearchPanel.rowHeight == 42)
        #expect(!panel.footerBar.isHidden)
        #expect(!panel.escBadge.isHidden)
        #expect(panel.escBadge.frame.width >= panel.escBadge.label.fittingSize.width + 10)
        // Row 0 must never be scrolled off the top when all rows fit inside visibleRows.
        #expect(panel.list.table.visibleRect.origin.y == 0)
        let rowView = try #require(panel.list.table.rowView(atRow: 1, makeIfNecessary: true))
        #expect(rowView is QuickSearchTableRowView)
        let cellView = try #require(
            panel.list.table.view(atColumn: 0, row: 1, makeIfNecessary: true) as? QuickSearchRowView)
        #expect(cellView.subtitleField.stringValue == "Example Stats")
        #expect(!cellView.zoneBadge.isHidden)
        #expect(cellView.zoneBadge.frame.width >= cellView.zoneBadge.label.fittingSize.width + 12)
        #expect(!cellView.shortcutBadge.isHidden)
        #expect(cellView.shortcutBadge.frame.width >= cellView.shortcutBadge.label.fittingSize.width + 10)

        panel.fill(QuickSearchContent(query: "zzz", rows: []), on: display)
        #expect(panel.footerBar.isHidden)
    }

    @Test("R2: QuickSearchFieldEditor handles ⌘A selectAll and standard Command editing key equivalents")
    func editingShortcutsInFieldEditor() throws {
        let panel = QuickSearchPanel(appIcon: { _ in nil })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        defer { panel.dismiss() }

        panel.present(QuickSearchContent(query: "hello world"), on: display)
        let editor = try #require(panel.field.currentEditor() as? NSTextView)
        #expect(editor.selectedRange == NSRange(location: 11, length: 0))

        func event(key: String, flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                    context: nil, characters: key.lowercased(), charactersIgnoringModifiers: key.lowercased(),
                    isARepeat: false, keyCode: 0))
        }

        let cmdA = try event(key: "a", flags: .command)
        #expect(editor.performKeyEquivalent(with: cmdA))
        #expect(editor.selectedRange == NSRange(location: 0, length: 11))

        #expect(
            QuickSearchFieldEditor.editingSelector(for: try event(key: "x", flags: .command)) == #selector(
                NSText.cut(_:)))
        #expect(
            QuickSearchFieldEditor.editingSelector(for: try event(key: "c", flags: .command)) == #selector(
                NSText.copy(_:)))
        #expect(
            QuickSearchFieldEditor.editingSelector(for: try event(key: "v", flags: .command)) == #selector(
                NSText.paste(_:)))
        #expect(
            QuickSearchFieldEditor.editingSelector(for: try event(key: "z", flags: .command))
                == #selector(QuickSearchTestEditActions.undo(_:)))
        #expect(
            QuickSearchFieldEditor.editingSelector(for: try event(key: "z", flags: [.command, .shift]))
                == #selector(QuickSearchTestEditActions.redo(_:)))
        #expect(QuickSearchFieldEditor.editingSelector(for: try event(key: "a", flags: [.command, .option])) == nil)
    }
}

@objc private protocol QuickSearchTestEditActions {
    func undo(_ sender: Any?)
    func redo(_ sender: Any?)
}
