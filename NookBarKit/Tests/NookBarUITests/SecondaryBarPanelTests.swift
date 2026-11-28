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

    private static func solidPNG(width: Int, height: Int, alpha: CGFloat = 1) -> Data {
        let rep = unwrapped(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.withAlphaComponent(alpha).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return unwrapped(rep.representation(using: .png, properties: [:]))
    }

    @Test("three members: the panel's size is their row's, under its item 34 pt from the top (R1, R1.d)")
    func layout() {
        let panel = panel()
        let anchor = BarAnchor(frame: ScreenRect(x: 1960, y: 1410, width: 40, height: 30), display: BarFixture.main)
        let frame = panel.layout(BarContent(cells: cells), anchor: anchor)
        #expect(frame == NSRect(x: 1900, y: 1364, width: 100, height: 42))
        #expect(views(SecondaryBarCell.self, in: panel.contentView).count == 3)
    }

    @Test(
        "wide Retina capture renders at 1:1 pointScale without distorting or mutating cached NSImage (SPEC-006 R1.a, R1.b)"
    )
    func retinaScaleWithoutMutatingCache() throws {
        let png = Self.solidPNG(width: 166, height: 44)
        let cachedBefore = try #require(WellPictureImageCache.shared.image(for: png))
        let originalCacheSize = cachedBefore.size

        let picture = ItemPicture(
            png: png, pixelWidth: 166, pixelHeight: 44, pointWidth: 83, pointScale: 2.0,
            hasTransparentBackground: true, glyphsAreLight: true)
        let cell = BarContent.Cell(key: BarFixture.key("stats"), appName: "Stats", width: 87, picture: picture)
        let image = try #require(SecondaryBarCell.image(for: cell, appIcon: { _ in nil }))
        #expect(abs(image.size.width - 83) < 0.01)
        #expect(abs(image.size.height - 22) < 0.01)
        #expect(cachedBefore.size == originalCacheSize)
    }

    @Test(
        "adaptive backdrop keeps matching-polarity glyphs box-free, exposes hover tracking, and wraps continuous corners (SPEC-006 R2.a, R2.b)"
    )
    func adaptiveBackdropAndHoverTracking() throws {
        let png = Self.solidPNG(width: 44, height: 44)
        let lightPicture = ItemPicture(
            png: png, pixelWidth: 44, pixelHeight: 44, pointWidth: 22, pointScale: 2.0,
            hasTransparentBackground: true, glyphsAreLight: true)
        let darkPicture = ItemPicture(
            png: png, pixelWidth: 44, pixelHeight: 44, pointWidth: 22, pointScale: 2.0,
            hasTransparentBackground: true, glyphsAreLight: false)

        let panel = panel()
        panel.appearance = NSAppearance(named: .aqua)
        _ = panel.layout(
            BarContent(cells: [
                BarContent.Cell(key: BarFixture.key("h1"), appName: "H1", width: 26, picture: lightPicture)
            ]),
            anchor: BarFixture.anchor)
        #expect(panel.contentView?.layer?.cornerRadius == 16)
        let lightCell = try #require(views(SecondaryBarCell.self, in: panel.contentView).first)
        // A dark slate backdrop matches light glyphs in Light Mode, so no extra per-cell box is painted.
        #expect(lightCell.layer?.backgroundColor == nil)
        #expect(!lightCell.trackingAreas.isEmpty)

        // When discordant dark glyph appears among mostly light glyphs, it receives contrasting pill backing.
        _ = panel.layout(
            BarContent(
                cells: [
                    BarContent.Cell(key: BarFixture.key("h1"), appName: "H1", width: 26, picture: lightPicture),
                    BarContent.Cell(key: BarFixture.key("h2"), appName: "H2", width: 26, picture: lightPicture),
                    BarContent.Cell(key: BarFixture.key("x"), appName: "X", width: 26, picture: darkPicture),
                ],
                notice: .noAccessibility),
            anchor: BarFixture.anchor)
        let cellsInDarkStrip = views(SecondaryBarCell.self, in: panel.contentView)
        #expect(cellsInDarkStrip.count == 3)
        #expect(cellsInDarkStrip[0].layer?.backgroundColor == nil)
        #expect(cellsInDarkStrip[2].layer?.backgroundColor != nil)
        let notice = try #require(view("secondary-bar.notice", in: panel) as? NSTextField)
        let color = try #require(notice.textColor?.usingColorSpace(.sRGB))
        #expect(color.redComponent > 0.7 && color.greenComponent > 0.7 && color.blueComponent > 0.7)

        // Hover / exit changes pill background and notifies onPointerHoverChanged.
        var hoveredEvents: [Bool] = []
        panel.onPointerHoverChanged = { hoveredEvents.append($0) }
        let content = try #require(panel.contentView as? SecondaryBarContentView)
        let event = try #require(
            NSEvent.mouseEvent(
                with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, clickCount: 0, pressure: 0))
        content.mouseEntered(with: event)
        content.mouseExited(with: event)
        #expect(hoveredEvents == [true, false])
        cellsInDarkStrip[0].mouseEntered(with: event)
        #expect(cellsInDarkStrip[0].layer?.backgroundColor != nil)
        cellsInDarkStrip[0].mouseExited(with: event)
        #expect(cellsInDarkStrip[0].layer?.backgroundColor == nil)

        // Predominantly dark glyphs select a frosted light slate backdrop (`darkBackdrop == false`), leaving dark glyphs
        // box-free and reading labels in dark ink.
        _ = panel.layout(
            BarContent(cells: [
                BarContent.Cell(
                    key: BarFixture.key("h1"), appName: "H1", width: 26, picture: darkPicture, itemName: "CPU"),
                BarContent.Cell(
                    key: BarFixture.key("h2"), appName: "H2", width: 26, picture: darkPicture, itemName: ""),
                BarContent.Cell(
                    key: BarFixture.key("h3"), appName: "H3", width: 26, picture: lightPicture, itemName: "Net"),
            ]),
            anchor: BarFixture.anchor)
        let cellsInLightStrip = views(SecondaryBarCell.self, in: panel.contentView)
        #expect(cellsInLightStrip.count == 3)
        #expect(cellsInLightStrip[0].layer?.backgroundColor == nil)
        #expect(cellsInLightStrip[2].layer?.backgroundColor != nil)
        #expect(cellsInLightStrip[0].toolTip == "H1 – CPU")
        #expect(cellsInLightStrip[1].toolTip == "H2")
        #expect(cellsInLightStrip[2].toolTip == "H3 – Net")
        #expect(
            BarContent.Cell(key: BarFixture.key("stats"), appName: "Stats", width: 24, itemName: "Stats").tooltipText
                == "Stats")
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

    /// 60 members of 22 pt: a row of 1556 pt.
    private let sixty = (0..<60).map { BarContent.Cell(key: BarFixture.key("m\($0)"), appName: "M", width: 22) }

    @Test(
        "R5.a of SPEC-FURL-2026-11-20-003: 60 members on the 1512 pt display: a 1496 × 42 pt bar, scrolled to the right end"
    )
    func sixtyMembersScroll() throws {
        let panel = panel()
        let frame = panel.layout(BarContent(cells: sixty), anchor: BarFixture.anchorB)
        #expect(frame.width == 1496)
        #expect(frame.height == 42)
        let scroll = try #require(views(RowScrollView.self, in: panel.contentView).first)
        #expect(views(SecondaryBarCell.self, in: panel.contentView).count == 60)
        #expect(scroll.frame.width == 1480)
        #expect(scroll.documentView?.frame.width == 1556)
        #expect(scroll.contentView.bounds.origin.x == 76)
    }

    @Test("R5.b of SPEC-FURL-2026-11-20-003: three members fit, and nothing scrolls", .tags(.negative))
    func threeMembersDoNotScroll() {
        let panel = panel()
        _ = panel.layout(BarContent(cells: cells), anchor: BarFixture.anchor)
        #expect(views(RowScrollView.self, in: panel.contentView).isEmpty)
        #expect(views(SecondaryBarCell.self, in: panel.contentView).count == 3)
    }

    @Test("R5.c of SPEC-FURL-2026-11-20-003: three lines of the wheel move the row 30 pt towards its left end")
    func wheelScrollsSideways() throws {
        let panel = panel()
        _ = panel.layout(BarContent(cells: sixty), anchor: BarFixture.anchorB)
        let scroll = try #require(views(RowScrollView.self, in: panel.contentView).first)
        scroll.scrollSideways(by: 30)
        #expect(scroll.contentView.bounds.origin.x == 46)
        scroll.scrollToRightEnd()
        let wheel = try #require(
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0))
        let event = try #require(NSEvent(cgEvent: wheel))
        #expect(!event.hasPreciseScrollingDeltas)
        #expect(event.scrollingDeltaY > 0)
        scroll.scrollWheel(with: event)
        let expected = 76 - min(76, Double(event.scrollingDeltaY) * RowScrollView.lineStep)
        #expect(abs(scroll.contentView.bounds.origin.x - expected) < 0.001)
        #expect(scroll.contentView.bounds.origin.x < 76)
    }

    @Test("R5.d of SPEC-FURL-2026-11-20-003: after the row scrolled, a click on a cell clicks that cell's item")
    func clickAfterScrolling() throws {
        let panel = panel()
        var clicks: [ItemKey] = []
        panel.onClick = { key, _ in clicks.append(key) }
        _ = panel.layout(BarContent(cells: sixty), anchor: BarFixture.anchorB)
        let scroll = try #require(views(RowScrollView.self, in: panel.contentView).first)
        scroll.scrollSideways(by: 40)
        let cell = try #require(views(SecondaryBarCell.self, in: panel.contentView).last)
        cell.performClick(nil)
        #expect(clicks == [BarFixture.key("m59")])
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

    @Test(
        "R1.a of SPEC-FURL-2026-11-21-007: a click the global monitor sees on the icon that opened the bar is the icon's to handle, so that it closes the bar"
    )
    func globalClickOnTheIcon() {
        let icon = NSRect(x: 1700, y: 1410, width: 24, height: 30)
        #expect(!SecondaryBarPanel.dismisses(globalClickAt: NSPoint(x: 1712, y: 1425), anchorFrame: icon))
    }

    @Test(
        "R1.b, R1.c of SPEC-FURL-2026-11-21-007: a click elsewhere, or with no icon frame known, still closes the bar",
        .tags(.negative))
    func globalClickElsewhere() {
        let icon = NSRect(x: 1700, y: 1410, width: 24, height: 30)
        #expect(SecondaryBarPanel.dismisses(globalClickAt: NSPoint(x: 900, y: 1425), anchorFrame: icon))
        #expect(SecondaryBarPanel.dismisses(globalClickAt: NSPoint(x: 1712, y: 1425), anchorFrame: nil))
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

    @Test("transparent light picture adds contrasting backing in Light Mode and drops it in Dark Mode (SPEC-001 R3.b)")
    func transparentCellContrast() {
        let lightPicture = ItemPicture(
            png: Data(), pixelWidth: 44, pixelHeight: 48, pointWidth: 22, hasTransparentBackground: true,
            glyphsAreLight: true)
        #expect(SecondaryBarCell.contrastingBackingColor(for: lightPicture, darkAppearance: false) != nil)
        #expect(SecondaryBarCell.contrastingBackingColor(for: lightPicture, darkAppearance: true) == nil)
    }

    @Test(
        "R4: SecondaryBarPanel renders AlwaysHiddenToggle, GroupFilterPills, own SF Symbol + badge cells, and MenuBarStyle tint/border"
    )
    func controlsOwnSymbolCellsAndStyleLook() throws {
        let panel = panel()
        let groupID = UUID(uuidString: "00000000-0000-0000-0000-000000000055")!
        var toggledAlwaysHidden = 0
        var selectedFilters: [UUID?] = []
        panel.onToggleAlwaysHidden = { toggledAlwaysHidden += 1 }
        panel.onSelectGroupFilter = { selectedFilters.append($0) }

        let groupCell = BarContent.Cell(
            key: ItemKey.ownItem(.group, id: groupID), appName: "Tools", width: 72,
            sfSymbol: "folder", badgeText: "Tools 2")
        let style = MenuBarStyle(
            fill: .gradient(
                StyleColor(red: 0.92, green: 0.94, blue: 0.98, alpha: 0.92),
                StyleColor(red: 0.85, green: 0.89, blue: 0.96, alpha: 0.92)),
            borderWidth: 2.0,
            borderColor: StyleColor(red: 0.2, green: 0.3, blue: 0.7, alpha: 0.8))
        let content = BarContent(
            cells: [cells[0], groupCell],
            alwaysHiddenToggle: BarContent.AlwaysHiddenToggle(isExpanded: false, count: 2),
            groupPills: [
                BarContent.GroupFilterPill(id: nil, title: "All", selected: true),
                BarContent.GroupFilterPill(id: groupID, title: "Tools", symbol: "folder", selected: false),
            ],
            styleLook: style)

        let frame = panel.layout(content, anchor: BarFixture.anchor)
        #expect(frame.height > 42)
        #expect(panel.contentView?.layer?.borderWidth == 2.0)

        let ahButton = try #require(view("secondary-bar.always-hidden-toggle", in: panel) as? NSButton)
        ahButton.performClick(nil)
        #expect(toggledAlwaysHidden == 1)

        let groupPill = try #require(view("secondary-bar.group.\(groupID.uuidString)", in: panel) as? NSButton)
        groupPill.performClick(nil)
        #expect(selectedFilters == [groupID])

        let renderedCells = views(SecondaryBarCell.self, in: panel.contentView)
        #expect(renderedCells.count == 2)
        #expect(renderedCells[1].title == "Tools 2")
        #expect(renderedCells[1].image != nil)
    }

    @Test("R2.c, R2.d of SPEC-FURL-2026-11-19-004: the not-shown notice in English and its reviewed Vietnamese")
    func notShownNotice() throws {
        let two =
            "This display's menu bar has no room for that item. Click it from the other display's menu bar, or move it to Visible in Settings › Menu Bar."
        let one = "The menu bar has no room to show that item. Move it to Visible in Settings › Menu Bar."
        #expect(ClickReason.notShown(otherDisplay: true).text == two)
        #expect(ClickReason.notShown(otherDisplay: false).text == one)
        let data = try Data(
            contentsOf: StringCatalogTests.repository.appending(
                path: "NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: Any])
        func vietnamese(_ key: String) -> String? {
            let entry = strings[key] as? [String: Any]
            let localizations = entry?["localizations"] as? [String: Any]
            let vi = localizations?["vi"] as? [String: Any]
            let unit = vi?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String
        }
        #expect(
            vietnamese(two)
                == "Thanh menu của màn hình này không còn chỗ cho mục đó. Hãy bấm nó từ thanh menu của màn hình kia, hoặc chuyển nó sang vùng Hiện trong Cài đặt › Thanh menu."
        )
        #expect(
            vietnamese(one)
                == "Thanh menu không còn chỗ để hiện mục đó. Hãy chuyển nó sang vùng Hiện trong Cài đặt › Thanh menu.")
    }

    @Test(
        "R2.a, R2.b, R2.c of SPEC-FURL-2026-11-21-003: the notice names the notch, in English and its reviewed Vietnamese"
    )
    func notShownNoticeNamesTheNotch() throws {
        let two =
            "There is no room for that item right of the notch. Click it in the other display's menu bar, or keep fewer items in Visible in Settings › Menu Bar."
        let one =
            "There is no room for that item right of the notch. Keep fewer items in Visible in Settings › Menu Bar."
        #expect(ClickReason.notShown(otherDisplay: true, notch: true).text == two)
        #expect(ClickReason.notShown(otherDisplay: false, notch: true).text == one)
        // R2.c: without a notch, the earlier sentences.
        #expect(
            ClickReason.notShown(otherDisplay: true, notch: false).text.hasPrefix("This display's menu bar has no room")
        )
        #expect(ClickReason.notShown(otherDisplay: false, notch: false).text.hasPrefix("The menu bar has no room"))
        let data = try Data(
            contentsOf: StringCatalogTests.repository.appending(
                path: "NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: Any])
        func vietnamese(_ key: String) -> [String] {
            let entry = strings[key] as? [String: Any]
            let localizations = entry?["localizations"] as? [String: Any]
            let vi = localizations?["vi"] as? [String: Any]
            let unit = vi?["stringUnit"] as? [String: Any]
            return [unit?["value"] as? String ?? "", unit?["state"] as? String ?? ""]
        }
        #expect(
            vietnamese(two) == [
                "Bên phải tai thỏ không còn chỗ cho mục đó. Hãy bấm nó trên thanh menu của màn hình kia, hoặc để ít mục hơn ở vùng Hiện trong Cài đặt › Thanh menu.",
                "translated",
            ])
        #expect(
            vietnamese(one) == [
                "Bên phải tai thỏ không còn chỗ cho mục đó. Hãy để ít mục hơn ở vùng Hiện trong Cài đặt › Thanh menu.",
                "translated",
            ])
    }

    @Test(
        "SPEC-NOOKBAR-2026-11-26-001 R4.a, R1.b: the default Nook Shelf draws a neutral slate backdrop, not the old indigo, with 16 pt corners and a 1 pt separator before ItemGroup cells",
        .tags(.negative))
    func nookShelfNeutralGlassAndGroupSeparator() throws {
        let panel = panel()
        let groupID = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!
        let groupCell = BarContent.Cell(
            key: ItemKey.ownItem(.group, id: groupID), appName: "Dev", width: 64,
            sfSymbol: "folder", badgeText: "Dev 3")
        _ = panel.layout(BarContent(cells: [cells[0], groupCell]), anchor: BarFixture.anchor)
        #expect(panel.contentView?.layer?.cornerRadius == 16)
        #expect(view("secondary-bar.group-separator", in: panel) != nil)

        // The backdrop's tint as drawn (r1-app-tests-7, R9): each stop is a slate, its blue at most 0.1 above its red.
        // The old indigo stops had blue 0.34 to 0.46 above red.
        let tint = try #require(panel.contentView?.layer?.sublayers?.lazy.compactMap { $0 as? CAGradientLayer }.first)
        let stops = try #require(tint.colors as? [CGColor])
        #expect(stops.count == 2)
        for stop in stops {
            let rgb = try #require(NSColor(cgColor: stop)?.usingColorSpace(.sRGB))
            #expect(rgb.blueComponent - rgb.redComponent <= 0.1)
        }
    }

    @Test(
        "R11 of SPEC-FURL-2026-11-28-001: on Studio Cobalt the shelf draws its blue nearly opaque under opaque white text, which keeps 4.5:1 over a light desktop"
    )
    func cobaltShelfKeepsItsTextReadable() throws {
        let panel = panel()
        _ = panel.layout(BarContent(cells: [], styleLook: StylePreset.studioCobalt.style), anchor: BarFixture.anchor)
        let empty = try #require(view("secondary-bar.empty", in: panel) as? NSTextField)
        let text = try #require(empty.textColor?.usingColorSpace(.sRGB))
        #expect(text.alphaComponent == 1)
        let tint = try #require(panel.contentView?.layer?.sublayers?.lazy.compactMap { $0 as? CAGradientLayer }.first)
        let stops = try #require(tint.colors as? [CGColor])
        #expect(!stops.isEmpty)
        for stop in stops {
            let rgb = try #require(NSColor(cgColor: stop)?.usingColorSpace(.sRGB))
            let drawn = StyleColor(
                red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent, alpha: rgb.alphaComponent)
            let ink = StyleColor(red: text.redComponent, green: text.greenComponent, blue: text.blueComponent)
            #expect(drawn.composited(over: .white).contrast(with: ink) >= 4.5)
        }
    }

    @Test("R8.b: opening the shelf again during its fade keeps it, and the fade's late end does not close it")
    func reopenDuringTheShelfFade() {
        let shelf = panel(reduceMotion: false)
        defer {
            // Stops its click monitors and orders it out, whatever the test reached.
            shelf.dismiss()
            shelf.finishDismiss(generation: shelf.transitionGeneration)
        }
        shelf.present(BarContent(cells: cells), anchor: BarFixture.anchor)
        shelf.dismiss()
        #expect(shelf.isDismissing)
        #expect(shelf.ignoresMouseEvents)
        let fading = shelf.transitionGeneration
        // A second dismiss() while it fades changes nothing.
        shelf.dismiss()
        #expect(shelf.transitionGeneration == fading)
        shelf.present(BarContent(cells: cells), anchor: BarFixture.anchor)
        #expect(!shelf.isDismissing)
        #expect(!shelf.ignoresMouseEvents)
        shelf.finishDismiss(generation: fading)
        #expect(shelf.isVisible)
        shelf.dismiss()
        shelf.finishDismiss(generation: shelf.transitionGeneration)
        #expect(!shelf.isVisible)
        #expect(shelf.alphaValue == 1)
    }

    @Test("R8: while the shelf's frame animates to a new size, its cells keep their distance from its right edge")
    func cellsKeepToTheRightEdgeWhileResizing() throws {
        let shelf = panel(reduceMotion: true)
        defer { shelf.dismiss() }
        shelf.present(BarContent(cells: cells), anchor: BarFixture.anchor)
        let content = try #require(shelf.contentView)
        let last = try #require(content.subviews.compactMap { $0 as? SecondaryBarCell }.last)
        let fromRight = content.bounds.maxX - last.frame.maxX
        content.setFrameSize(NSSize(width: content.bounds.width - 40, height: content.bounds.height))
        #expect(abs((content.bounds.maxX - last.frame.maxX) - fromRight) < 0.5)
    }

}
