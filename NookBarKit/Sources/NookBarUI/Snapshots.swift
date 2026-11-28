#if DEBUG
    import AppKit
    import NookBarCore
    import QuartzCore

    /// What `make snapshots` draws (Debug builds only): NookBar's windows as the app shows them, and its menus as text,
    /// in the language the snapshot run starts with.
    public enum Snapshots {
        /// A window as PNG data, with its text (`describe(_:depth:)`).
        public struct Picture {
            public let png: Data?
            public let text: String
        }

        /// Draws a window as the window server shows it, Liquid Glass included; `NookBarSnapshots` sets it to its
        /// ScreenCaptureKit capture. Without it, or when it gives nothing, `cacheDisplay` draws the window.
        public static var capture: (@MainActor (NSWindow) async -> Data?)?

        /// `window` as a picture with `text`, whose first line says what drew it (R12 of the slice 2 spec): the window
        /// server, through `capture`, or `cacheDisplay`, which leaves out what only the window server draws, such as
        /// the Liquid Glass of a sidebar's selected row.
        static func picture(
            of window: NSWindow, text: String, capture: (@MainActor (NSWindow) async -> Data?)?
        ) async -> Picture {
            if let capture, let png = await capture(window) {
                return Picture(png: png, text: "picture: window server\n" + text)
            }
            return Picture(png: png(of: window), text: "picture: cacheDisplay\n" + text)
        }

        /// The Settings window at `section`, `height` points tall when given (as far as the main display allows), as for
        /// the list of items below Menu Bar's Hiding settings.
        public static func settingsWindow(
            model: SettingsModel, section: SettingsSection, appearance: NSAppearance.Name, height: Double? = nil
        ) async -> Picture {
            model.open(at: section)
            // The controller is the window's delegate, held weakly: it lives until the picture is taken.
            let controller = SettingsWindowController(model: model)
            let window = controller.makeWindow()
            if let height {
                let room = (NSScreen.main?.visibleFrame.height ?? 900) - 40
                window.setContentSize(NSSize(width: window.contentLayoutRect.width, height: min(height, room)))
            }
            let taken = await showing(window, appearance: appearance) { window in
                await picture(of: window, text: describe(window, settings: model), capture: capture)
            }
            withExtendedLifetime(controller) {}
            return taken
        }

        /// The welcome window at `step` (ONB-01, ONB-04), with the step's number after its title in the text.
        public static func welcomeWindow(
            model: WelcomeModel, icon: NSImage?, step: WelcomeStep, appearance: NSAppearance.Name
        ) async -> Picture {
            model.show(step)
            let controller = WelcomeWindowController(model: model, icon: icon, present: { _ in })
            return await showing(controller.makeWindow(), appearance: appearance) { window in
                var lines = describe(window).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                lines.insert("step: \(step.number) of \(WelcomeStep.allCases.count)", at: min(1, lines.count))
                return await picture(of: window, text: lines.joined(separator: "\n"), capture: capture)
            }
        }

        /// NookBar's six icon styles as its status item draws them, then the chevron turned for an open Hidden (R10).
        public static func iconStyles(logo: NSImage?, appearance: NSAppearance.Name) async -> Picture {
            let count = IconStyle.allCases.count + 1
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: max(320, count * 40 + 24), height: 44), styleMask: [.titled],
                backing: .buffered, defer: false)
            window.title = String(localized: "Icon", bundle: .module)
            let stack = NSStackView()
            stack.spacing = 12
            stack.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
            var names: [String] = []
            for style in IconStyle.allCases + [.chevron] {
                let button = NSButton(frame: NSRect(x: 0, y: 0, width: 28, height: 24))
                button.isBordered = false
                button.title = ""
                button.widthAnchor.constraint(equalToConstant: 28).isActive = true
                button.heightAnchor.constraint(equalToConstant: 24).isActive = true
                let turned = names.count == IconStyle.allCases.count
                let chevron = StatusItemController.apply(style, to: button, logo: logo?.copy() as? NSImage)
                chevron?.turn(expanded: turned, reduceMotion: true)
                names.append(turned ? "chevron, Hidden open" : style.rawValue)
                stack.addArrangedSubview(button)
            }
            window.contentView = stack
            return await showing(window, appearance: appearance) { window in
                await picture(
                    of: window, text: describe(window) + "\nstyles: " + names.joined(separator: ", "), capture: capture)
            }
        }

        /// The Arrow gap as the menu bar draws it (R2 of SPEC-FURL-2026-11-19-002, U4 of SPEC-FURL-2026-11-24-005):
        /// Hidden's divider with its solid line, its extension's arrow and NookBar's chevron icon sitting right beside
        /// it once outer control margins are trimmed.
        public static func dividerGap(appearance: NSAppearance.Name) async -> Picture {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 220, height: 44), styleMask: [.titled], backing: .buffered,
                defer: false)
            window.title = String(localized: "Gap beside the divider", bundle: .module)
            let stack = NSStackView()
            stack.spacing = 2
            stack.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
            for line in [ControlState.Line.solid, .arrow] {
                stack.addArrangedSubview(NSImageView(image: DividerLine.image(line)))
            }
            let icon = NSButton(frame: NSRect(x: 0, y: 0, width: 28, height: 24))
            icon.isBordered = false
            icon.title = ""
            icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 24).isActive = true
            _ = StatusItemController.apply(.chevron, to: icon, logo: nil)
            stack.addArrangedSubview(icon)
            window.contentView = stack
            return await showing(window, appearance: appearance) { window in
                await picture(
                    of: window, text: describe(window) + "\nmarks: divider line, arrow, chevron icon", capture: capture)
            }
        }

        /// The style's overlays as they paint a 30 pt bar (STYLE-02 to STYLE-04, STYLE-13; R3, R12 of slice 11), one
        /// look per row over a backdrop of light and dark stripes, as a wallpaper behind the menu bar, as `pills` when
        /// given (STYLE-09, slice 14): its text names each look's fill, radius, border, shadow and pills.
        public static func styleOverlays(
            _ styles: [MenuBarStyle], pills: [ScreenRect]? = nil, appearance: NSAppearance.Name
        ) async -> Picture {
            let width = 640.0
            let rowHeight = 30 + StyleShadow.extent + 12
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: width, height: rowHeight * Double(styles.count) + 12),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.title = String(localized: "Appearance", bundle: .module)
            let content = NSView(frame: NSRect(origin: .zero, size: window.contentLayoutRect.size))
            content.wantsLayer = true
            let stripes = CAGradientLayer()
            stripes.frame = content.bounds
            stripes.colors = [
                CGColor(srgbRed: 0.93, green: 0.85, blue: 0.62, alpha: 1),
                CGColor(srgbRed: 0.18, green: 0.32, blue: 0.5, alpha: 1),
            ]
            stripes.startPoint = CGPoint(x: 0, y: 0.5)
            stripes.endPoint = CGPoint(x: 1, y: 0.5)
            content.layer?.addSublayer(stripes)
            var names: [String] = []
            for (index, style) in styles.enumerated() {
                let height = 30 + (style.shadow ? StyleShadow.extent : 0)
                let top = content.bounds.height - 12 - Double(index) * rowHeight
                let view = StyleLookView(
                    look: OverlayLook(style: style, barHeight: 30, darkBar: appearance == .darkAqua, pills: pills),
                    frame: NSRect(x: 12, y: top - height, width: width - 24, height: height))
                view.autoresizingMask = []
                content.addSubview(view)
                view.place()
                names.append(
                    "\(style.fill.kind.rawValue), radius \(Int(style.cornerRadius)), border \(style.borderWidth), "
                        + "shadow \(style.shadow ? "on" : "off")" + (pills.map { ", \($0.count) pills" } ?? ""))
            }
            window.contentView = content
            return await showing(window, appearance: appearance) { window in
                await picture(
                    of: window, text: describe(window) + "\nlooks: " + names.joined(separator: "; "), capture: capture)
            }
        }

        /// The secondary bar with `content`, laid out for a display `maximumWidth` points wide less its margins, as the
        /// window server draws it near the bottom-left corner of the screen (R1, R7): its text lists the members' apps,
        /// then the texts and buttons AppKit draws in it.
        public static func secondaryBar(
            _ content: BarContent, appIcon: @escaping (String) -> NSImage?, maximumWidth: Double,
            appearance: NSAppearance.Name
        ) async -> Picture {
            let panel = SecondaryBarPanel(appIcon: appIcon, reduceMotion: { true }, isTagged: { _ in false })
            panel.title = String(localized: "Secondary Bar", bundle: .module)
            let display = DisplayMetrics(
                frame: ScreenRect(x: 0, y: 0, width: maximumWidth + 2 * MenuBarGeometry.panelMargin, height: 900),
                visibleFrame: ScreenRect(x: 0, y: 0, width: maximumWidth + 2 * MenuBarGeometry.panelMargin, height: 870)
            )
            _ = panel.layout(
                content,
                anchor: BarAnchor(
                    frame: ScreenRect(x: display.frame.maxX, y: 870, width: 0, height: 30), display: display))
            return await showing(panel, appearance: appearance) { window in
                var lines = describe(window).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                lines.insert(
                    "members: "
                        + (content.cells.isEmpty ? "none" : content.cells.map(\.appName).joined(separator: ", ")),
                    at: min(1, lines.count))
                return await picture(of: window, text: lines.joined(separator: "\n"), capture: capture)
            }
        }

        /// Quick Search with `content`, laid out for a 2560 pt display and drawn near the bottom-left corner of the screen,
        /// ordered in but never made key (R1, R2, R4 of slice 7): its text lists the rows with their zones and
        /// shortcuts, then the texts and buttons AppKit draws in it.
        public static func quickSearch(
            _ content: QuickSearchContent, appIcon: @escaping (String) -> NSImage?, appearance: NSAppearance.Name
        ) async -> Picture {
            let panel = QuickSearchPanel(appIcon: appIcon, reduceMotion: { true })
            let display = DisplayMetrics(
                frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
                visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
            panel.fill(content, on: display)
            return await showing(panel, appearance: appearance) { window in
                var lines = describe(window).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                let rows = content.rows.map { row in
                    ([row.name, row.appName, row.zone?.title, row.shortcut] as [String?]).compactMap { $0 }
                        .joined(separator: ", ")
                }
                lines.insert(
                    "rows: " + (rows.isEmpty ? "none" : rows.joined(separator: "; ")), at: min(1, lines.count))
                return await picture(of: window, text: lines.joined(separator: "\n"), capture: capture)
            }
        }

        /// The permission helper with `content` (R3, R6 of SPEC-FURL-2026-11-16-001), drawn near the bottom-left corner of
        /// the screen rather than beside System Settings: its text names the permission, what to do and its buttons.
        public static func permissionHelper(
            _ content: PermissionHelperContent, icon: NSImage?, appearance: NSAppearance.Name
        ) async -> Picture {
            let panel = PermissionHelperPanel(bundleURL: URL(fileURLWithPath: "/Applications/NookBar.app"), icon: icon)
            panel.setContent(content)
            return await showing(panel, appearance: appearance) { window in
                await picture(of: window, text: describe(window), capture: capture)
            }
        }

        /// The "restart now?" question that choosing `choice` in Settings asks; the PNG is the question's sheet.
        public static func restartQuestion(model: SettingsModel, choosing choice: InterfaceLanguage) async -> Picture {
            model.open(at: .general)
            let controller = SettingsWindowController(model: model)
            let taken = await showing(controller.makeWindow(), appearance: .aqua) { window in
                model.language.choose(choice)
                try? await Task.sleep(for: .milliseconds(900))
                return await sheetPicture(of: window)
            }
            withExtendedLifetime(controller) {}
            return taken
        }

        /// The "reset all settings?" question of General's Reset All Settings…; the PNG is the question's sheet.
        public static func resetQuestion(model: SettingsModel) async -> Picture {
            model.open(at: .general)
            let controller = SettingsWindowController(model: model)
            let taken = await showing(controller.makeWindow(), appearance: .aqua) { window in
                model.askToReset()
                try? await Task.sleep(for: .milliseconds(900))
                defer { model.cancelReset() }
                return await sheetPicture(of: window)
            }
            withExtendedLifetime(controller) {}
            return taken
        }

        /// The sheet `window` shows, with the window's text; no PNG when no sheet shows. The window server draws a sheet
        /// with its window, so its picture is the window with the sheet over it; `cacheDisplay` draws the sheet alone.
        private static func sheetPicture(of window: NSWindow) async -> Picture {
            guard let sheet = window.attachedSheet else { return Picture(png: nil, text: describe(window)) }
            if let capture, let png = await capture(window) {
                return Picture(png: png, text: "picture: window server\n" + describe(window))
            }
            return Picture(png: png(of: sheet), text: "picture: cacheDisplay\n" + describe(window))
        }

        /// A menu's items, one per line with their key equivalents, submenus indented and separators as `---`.
        public static func describe(_ menu: NSMenu, depth: Int = 0) -> String {
            let indent = String(repeating: "  ", count: depth)
            return menu.items.map { item in
                if item.isSeparatorItem {
                    return indent + "---"
                }
                let key = item.keyEquivalent.isEmpty ? "" : "  ⌘" + item.keyEquivalent.uppercased()
                let submenu = item.submenu.map { "\n" + describe($0, depth: depth + 1) } ?? ""
                // A checked item, as the profile in use or Focus Mode while it is on (slice 8).
                let check = item.state == .on ? "✓ " : ""
                return indent + check + item.title + key + submenu
            }
            .joined(separator: "\n")
        }

        /// `describe(_:depth:)` of the Settings window with its top workspaces and active sub-sections after the title.
        public static func describe(_ window: NSWindow, settings model: SettingsModel) -> String {
            var lines = describe(window).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            // The buttons the header draws, from the same list (r1-app-tests-5); section pills only when the workspace
            // has more than one section (R7).
            let workspaceRows = model.workspaceButtons.map { button in
                "workspace: " + button.target.title + (button.isSelected ? " (selected)" : "")
            }
            let sectionRows = model.sectionButtons.map { button in
                "section: " + button.target.title + (button.isSelected ? " (selected)" : "")
            }
            lines.insert(contentsOf: workspaceRows + sectionRows, at: min(1, lines.count))
            return lines.joined(separator: "\n")
        }

        /// A window's title, then the tabs, buttons and text fields that AppKit draws in it, in order, then its sheet,
        /// indented. What SwiftUI draws itself, such as a Form's pickers, shows in the PNG and is not listed; a
        /// `cacheDisplay` PNG also leaves out what only the window server draws, such as Liquid Glass.
        public static func describe(_ window: NSWindow, depth: Int = 0) -> String {
            let indent = String(repeating: "  ", count: depth)
            var lines = [indent + "window: " + (window.title.isEmpty ? "(untitled)" : window.title)]
            func visit(_ view: NSView) {
                guard !view.isHidden else { return }
                switch view {
                case let tabs as NSTabView:
                    for item in tabs.tabViewItems {
                        let selected = item === tabs.selectedTabViewItem ? " (selected)" : ""
                        lines.append(indent + "tab: " + item.label + selected)
                    }
                case let button as NSButton where !button.title.isEmpty:
                    lines.append(indent + "button: " + button.title)
                    return
                case let field as NSTextField where !field.stringValue.isEmpty:
                    lines.append(indent + "text: " + field.stringValue)
                    return
                default:
                    break
                }
                view.subviews.forEach(visit)
            }
            window.contentView.map(visit)
            if let sheet = window.attachedSheet {
                lines.append(describe(sheet, depth: depth + 1))
            }
            return lines.joined(separator: "\n")
        }

        /// Shows `window` for a moment near the bottom-left corner of the screen, then hides it: a grouped Form, like
        /// any scroll view, draws nothing in a window that is off screen.
        private static func showing(
            _ window: NSWindow,
            appearance: NSAppearance.Name,
            _ picture: (NSWindow) async -> Picture
        ) async -> Picture {
            defer { window.orderOut(nil) }
            window.appearance = NSAppearance(named: appearance)
            if let screen = NSScreen.main {
                window.setFrameOrigin(screen.visibleFrame.origin)
            }
            window.orderFrontRegardless()
            if window.attachedSheet == nil {
                window.makeFirstResponder(nil)
            }
            try? await Task.sleep(for: .milliseconds(900))
            if window.attachedSheet == nil {
                window.makeFirstResponder(nil)
                window.displayIfNeeded()
            }
            return await picture(window)
        }

        /// The whole window, title bar included, in sRGB.
        private static func png(of window: NSWindow) -> Data? {
            guard let view = window.contentView?.superview ?? window.contentView,
                let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { return nil }
            view.cacheDisplay(in: view.bounds, to: picture)
            let srgb = picture.converting(to: .sRGB, renderingIntent: .default) ?? picture
            return srgb.representation(using: .png, properties: [:])
        }
    }
#endif
