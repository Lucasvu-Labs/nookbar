import AppKit

/// Furl is an agent app and never shows a menu bar, but key equivalents only reach windows through the main
/// menu. This hidden one gives the Settings window ⌘W, ⌘Q and the standard editing keys.
public enum MainMenu {
    public static func make() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(
            submenu(
                "NookBar",
                [item(String(localized: "Quit Furl", bundle: .module), #selector(NSApplication.terminate(_:)), "q")]
            )
        )
        menu.addItem(
            submenu(
                String(localized: "Edit", bundle: .module),
                [
                    item(String(localized: "Cut", bundle: .module), #selector(NSText.cut(_:)), "x"),
                    item(String(localized: "Copy", bundle: .module), #selector(NSText.copy(_:)), "c"),
                    item(String(localized: "Paste", bundle: .module), #selector(NSText.paste(_:)), "v"),
                    item(String(localized: "Select All", bundle: .module), #selector(NSText.selectAll(_:)), "a"),
                ]
            )
        )
        menu.addItem(
            submenu(
                String(localized: "Window", bundle: .module),
                [item(String(localized: "Close", bundle: .module), #selector(NSWindow.performClose(_:)), "w")]
            )
        )
        return menu
    }

    /// Items have no target, so each action goes to the first responder, as in a regular app menu.
    private static func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        NSMenuItem(title: title, action: action, keyEquivalent: key)
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        items.forEach(submenu.addItem)
        item.submenu = submenu
        return item
    }
}
