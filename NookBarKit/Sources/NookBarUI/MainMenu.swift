import AppKit

/// The main menu. NookBar shows no menu bar of its own, but while Settings is in front the menu gives it the usual
/// key equivalents: ⌘, for Settings, ⌘W to close the window and ⌘Q to quit.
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

        let windowMenu = NSMenu(title: String(localized: "Window", bundle: .module))
        windowMenu.addItem(
            NSMenuItem(
                title: String(localized: "Close", bundle: .module),
                action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"
            )
        )

        let main = NSMenu()
        for submenu in [appMenu, windowMenu] {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }
}
