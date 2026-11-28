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
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.level == .floating)
        #expect(panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!panel.hidesOnDeactivate)
    }

    @Test("its frame is 680 pt wide, centred, its top 20 % of the display's height below the top (R1, R5)")
    func frame() {
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        panel.present(QuickSearchContent(), on: display)
        defer { panel.dismiss() }
        let frame = panel.frame
        #expect(frame.width == 680)
        #expect(frame.midX == 1280)
        #expect(abs(frame.maxY - 1152) < 0.5)
    }

    @Test("↑ ↓ move, Return clicks left, ⌥Return right, Escape closes (R3)")
    func keys() {
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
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
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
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
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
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
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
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
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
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
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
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
        "SPEC-NOOKBAR-2026-11-26-001 R5: QuickSearchPanel uses NSGlassEffectView with 16 pt cornerRadius and 680 pt width"
    )
    func usesGlassEffectBackdrop() throws {
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        panel.fill(QuickSearchContent(query: "wi"), on: display)
        let glass = try #require(panel.contentView as? NSGlassEffectView)
        #expect(glass.style == .regular)
        #expect(glass.cornerRadius == 16)
        let container = try #require(glass.contentView)
        #expect(panel.field.isDescendant(of: container))
        #expect(panel.frame.width == 680)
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
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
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
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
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

    @Test(
        "SPEC-NOOKBAR-2026-11-26-001 R5.a: 2-pane QuickSearchPanel enforces 196 pt minimum body height, updates QuickSearchInspectorView on selection, hides nil zone/shortcut, and dispatches Open/Right-Click actions"
    )
    func twoPaneInspectorUpdatesAndDispatchesActions() {
        let panel = QuickSearchPanel(appIcon: { _ in NSImage(size: NSSize(width: 16, height: 16)) })
        let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        var clicks: [ClickButton] = []
        panel.onActivate = { clicks.append($0) }

        let rows = [
            QuickSearchContent.Row(
                key: BarFixture.key("wifi"), name: "Wi-Fi", appName: "Control Center", zone: .visible,
                shortcut: "⌃⌥W", picture: nil),
            QuickSearchContent.Row(
                key: BarFixture.key("docker"), name: "Docker Desktop", appName: "Docker", zone: .hidden,
                shortcut: nil, picture: nil),
        ]
        // Selection = 1 (second row: zone = .hidden, shortcut = nil), only 2 rows -> body height >= 196 pt.
        panel.fill(QuickSearchContent(query: "", rows: rows, selection: 1), on: display)
        #expect(!panel.inspector.isHidden)
        #expect(panel.inspector.frame.width == 299)
        #expect(panel.inspector.frame.height >= 196)
        #expect(panel.inspector.titleField.stringValue == "Docker Desktop")
        #expect(!panel.inspector.zoneRow.isHidden)
        #expect(panel.inspector.zoneBadge.stringValue == Zone.hidden.title)
        #expect(panel.inspector.shortcutRow.isHidden)

        panel.inspector.rightClickButton.performClick(nil)
        panel.inspector.openButton.performClick(nil)
        #expect(clicks == [.right, .left])

        // Empty rows hide the inspector and expand message across full width.
        panel.fill(QuickSearchContent(query: "no-match", rows: []), on: display)
        #expect(panel.inspector.isHidden)
    }

    @Test(
        "r2-c1-app-visual-identity-a11y-4, -5, r3-c2-c3-app-display-accommodations-4: the inspector shows no bundle ID, reads Zone and Shortcut as label and value, keeps its icon from VoiceOver, and draws in its own appearance"
    )
    func inspectorTextAccessibilityAndAppearance() throws {
        let inspector = QuickSearchInspectorView(frame: NSRect(x: 0, y: 0, width: 299, height: 220))
        let currentIsDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        inspector.appearance = NSAppearance(named: currentIsDark ? .aqua : .darkAqua)
        // An item without an Accessibility title is named after its app: no subtitle, never its bundle ID.
        inspector.show(
            QuickSearchContent.Row(
                key: BarFixture.key("dropbox"), name: "Dropbox", appName: "Dropbox", zone: .hidden, shortcut: "⌃⌥D",
                picture: nil),
            appIcon: { _ in nil })
        #expect(inspector.subtitleField.stringValue.isEmpty)
        #expect(inspector.subtitleField.isHidden)

        // VoiceOver reads each meta row as one element with its label and value.
        #expect(inspector.zoneRow.isAccessibilityElement())
        #expect(inspector.zoneRow.accessibilityLabel() == "Zone")
        #expect(inspector.zoneRow.accessibilityValue() as? String == Zone.hidden.title)
        #expect(inspector.shortcutRow.isAccessibilityElement())
        #expect(inspector.shortcutRow.accessibilityLabel() == "Shortcut")
        #expect(inspector.shortcutRow.accessibilityValue() as? String == "⌃⌥D")
        // The icon repeats the title, so VoiceOver passes it by.
        func all(_ view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(all) }
        let images = all(inspector).compactMap { $0 as? NSImageView }
        #expect(!images.isEmpty)
        #expect(images.allSatisfy { !$0.isAccessibilityElement() })

        // Its surfaces resolve in its own appearance, not the one current when they are set: labelColor is white in
        // Dark Mode and black in Light Mode.
        let background = try #require(
            inspector.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) })
        #expect(currentIsDark ? background.redComponent < 0.5 : background.redComponent > 0.5)
    }

    @Test(
        "R8: opening springs from 97 % about the middle, and the dismissal fades without asking to close or taking keys"
    )
    func openSpringAndDismissFade() throws {
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { false })
        defer {
            panel.finishDismiss(generation: panel.transitionGeneration)
            panel.orderOut(nil)
        }
        var reasons: [QuickSearchController.CloseReason] = []
        panel.onDismissRequest = { reasons.append($0) }
        panel.present(QuickSearchContent(query: "temp"), on: Self.display)
        let spring = try #require(panel.containerLayer?.animation(forKey: "openScale") as? CASpringAnimation)
        let from = try #require((spring.fromValue as? NSValue)?.caTransform3DValue)
        #expect(abs(from.m11 - 0.97) < 0.0001)
        #expect(abs(from.m41 - 340.0 * (1.0 - 0.97)) < 0.0001)

        panel.dismiss()
        #expect(panel.field.stringValue.isEmpty)
        #expect(panel.isVisible)
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        // The fade's own loss of key status asks nothing.
        panel.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: panel))
        #expect(reasons.isEmpty)
    }

    @Test("R8.a: opening again during the fade shows the panel whole, and the fade's late end does not close it")
    func reopenDuringTheFade() {
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { false })
        defer {
            panel.finishDismiss(generation: panel.transitionGeneration)
            panel.orderOut(nil)
        }
        panel.present(QuickSearchContent(query: "temp"), on: Self.display)
        panel.dismiss()
        let fading = panel.transitionGeneration
        panel.present(QuickSearchContent(query: "again"), on: Self.display)
        #expect(!panel.isDismissing)
        #expect(!panel.ignoresMouseEvents)
        #expect(panel.canBecomeKey)
        panel.finishDismiss(generation: fading)
        #expect(panel.isVisible)
        // The end of the dismissal under way orders the panel out and leaves it whole for the next opening.
        panel.dismiss()
        panel.finishDismiss(generation: panel.transitionGeneration)
        #expect(!panel.isVisible)
        #expect(panel.alphaValue == 1)
    }

    @Test("R8: with Reduce Motion the panel goes at once", .tags(.negative))
    func reduceMotionDismissesAtOnce() {
        let panel = QuickSearchPanel(appIcon: { _ in nil }, reduceMotion: { true })
        panel.present(QuickSearchContent(query: "temp"), on: Self.display)
        panel.dismiss()
        #expect(!panel.isVisible)
        #expect(!panel.isDismissing)
    }

    private static let display = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
}

@objc private protocol QuickSearchTestEditActions {
    func undo(_ sender: Any?)
    func redo(_ sender: Any?)
}
