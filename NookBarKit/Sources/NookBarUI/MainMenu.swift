import AppKit

@objc private protocol EditMenuActions {
    func undo(_ sender: Any?)
    func redo(_ sender: Any?)
}

/// The main menu. NookBar shows no menu bar of its own, but while Settings is in front the menu gives it the usual
/// key equivalents: ⌘, for Settings, standard Edit commands (⌘Z, ⇧⌘Z, ⌘X, ⌘C, ⌘V, ⌘A), ⌘W to close the window and
/// ⌘Q to quit.
public enum MainMenu {
    public static func make(openSettings: @escaping () -> Void) -> NSMenu {
        // The menu bar names the first menu after the app, whatever its title.
        let appMenu = NSMenu(title: "NookBar")
        appMenu.addItem(
            MenuAction.item(
                title: String(localized: "Settings…", bundle: .module),
                keyEquivalent: ",",
                handler: openSettings
            )
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            NSMenuItem(
                title: String(localized: "Quit NookBar", bundle: .module),
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )

        let editMenu = NSMenu(title: String(localized: "Edit", bundle: .module))
        editMenu.addItem(
            NSMenuItem(
                title: String(localized: "Undo", bundle: .module),
                action: #selector(EditMenuActions.undo(_:)),
                keyEquivalent: "z"
            )
        )
        editMenu.addItem(
            NSMenuItem(
                title: String(localized: "Redo", bundle: .module),
                action: #selector(EditMenuActions.redo(_:)),
                keyEquivalent: "Z"
            )
        )
        editMenu.addItem(.separator())
        editMenu.addItem(
            NSMenuItem(
                title: String(localized: "Cut", bundle: .module),
                action: #selector(NSText.cut(_:)),
                keyEquivalent: "x"
            )
        )
        editMenu.addItem(
            NSMenuItem(
                title: String(localized: "Copy", bundle: .module),
                action: #selector(NSText.copy(_:)),
                keyEquivalent: "c"
            )
        )
        editMenu.addItem(
            NSMenuItem(
                title: String(localized: "Paste", bundle: .module),
                action: #selector(NSText.paste(_:)),
                keyEquivalent: "v"
            )
        )
        editMenu.addItem(
            NSMenuItem(
                title: String(localized: "Delete", bundle: .module),
                action: #selector(NSText.delete(_:)),
                keyEquivalent: ""
            )
        )
        editMenu.addItem(
            NSMenuItem(
                title: String(localized: "Select All", bundle: .module),
                action: #selector(NSText.selectAll(_:)),
                keyEquivalent: "a"
            )
        )

        let windowMenu = NSMenu(title: String(localized: "Window", bundle: .module))
        windowMenu.addItem(
            NSMenuItem(
                title: String(localized: "Close", bundle: .module),
                action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"
            )
        )

        let main = NSMenu()
        for submenu in [appMenu, editMenu, windowMenu] {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }
}
