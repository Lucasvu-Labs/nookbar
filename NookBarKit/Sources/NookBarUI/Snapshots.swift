#if DEBUG
    import AppKit
    import NookBarCore

    /// What `make snapshots` draws (Debug builds only): NookBar's windows as the app shows them, and its menus as text,
    /// in the language the snapshot run starts with.
    public enum Snapshots {
        /// A window as PNG data, with its text (`describe(_:depth:)`).
        public struct Picture {
            public let png: Data?
            public let text: String
        }

        /// The Settings window at `section`.
        public static func settingsWindow(
            model: SettingsModel, section: SettingsSection, appearance: NSAppearance.Name
        ) async -> Picture {
            model.open(at: section)
            return await showing(SettingsWindowController(model: model).makeWindow(), appearance: appearance) {
                window in
                Picture(png: png(of: window), text: describe(window, sidebar: model))
            }
        }

        /// The "restart now?" question that choosing `choice` in Settings asks; the PNG is the question's sheet.
        public static func restartQuestion(model: SettingsModel, choosing choice: InterfaceLanguage) async -> Picture {
            model.open(at: .general)
            return await showing(SettingsWindowController(model: model).makeWindow(), appearance: .aqua) { window in
                model.language.choose(choice)
                try? await Task.sleep(for: .milliseconds(900))
                return Picture(png: window.attachedSheet.flatMap(png(of:)), text: describe(window))
            }
        }

        /// The "reset all settings?" question of General's Reset All Settings…; the PNG is the question's sheet.
        public static func resetQuestion(model: SettingsModel) async -> Picture {
            model.open(at: .general)
            return await showing(SettingsWindowController(model: model).makeWindow(), appearance: .aqua) { window in
                model.askToReset()
                try? await Task.sleep(for: .milliseconds(900))
                defer { model.cancelReset() }
                return Picture(png: window.attachedSheet.flatMap(png(of:)), text: describe(window))
            }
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
                return indent + item.title + key + submenu
            }
            .joined(separator: "\n")
        }

        /// `describe(_:depth:)` of the Settings window with its sidebar's rows after the title. SwiftUI draws the rows
        /// itself, and the PNG shows the selected one as a dark block, since only the window server draws its Liquid
        /// Glass highlight; the rows come from the model the sidebar's `List` shows.
        public static func describe(_ window: NSWindow, sidebar model: SettingsModel) -> String {
            var lines = describe(window).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let rows = model.sections.map { section in
                "sidebar: " + section.title + (section == model.selection ? " (selected)" : "")
            }
            lines.insert(contentsOf: rows, at: min(1, lines.count))
            return lines.joined(separator: "\n")
        }

        /// A window's title, then the tabs, buttons and text fields that AppKit draws in it, in order, then its sheet,
        /// indented. The PNG leaves out what only the window server draws, such as the labels of a Liquid Glass tab
        /// bar; what SwiftUI draws itself, such as a Form's pickers, shows in the PNG and is not listed.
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
            try? await Task.sleep(for: .milliseconds(900))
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
