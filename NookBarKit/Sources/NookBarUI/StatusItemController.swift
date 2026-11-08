import AppKit
import NookBarCore

/// NookBar's one status item and its menu.
public final class StatusItemController {
    /// Where macOS keeps the item's position in NookBar's defaults.
    public static let autosaveName = "NookBarStatusItem"

    private let item: NSStatusItem

    public init(image: NSImage?, openSettings: @escaping () -> Void, quit: @escaping () -> Void) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = Self.autosaveName
        if let button = item.button {
            Self.configure(button, image: image)
        }
        item.menu = Self.makeMenu(openSettings: openSettings, quit: quit)
    }

    /// The icon's image, its label for VoiceOver, and the accessibility identifier by which NookBar finds its own icon
    /// in a reading of the menu bar (HIDE-33, BAR-16).
    static func configure(_ button: NSButton, image: NSImage?) {
        image?.isTemplate = true
        button.image = image
        button.setAccessibilityLabel("NookBar")
        button.setAccessibilityIdentifier(ControlItem.icon.identifier)
    }

    /// Settings… (⌘,) and Quit NookBar (⌘Q).
    public static func makeMenu(openSettings: @escaping () -> Void, quit: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(
            MenuAction.item(
                title: String(localized: "Settings…", bundle: .module),
                keyEquivalent: ",",
                handler: openSettings
            )
        )
        menu.addItem(.separator())
        menu.addItem(
            MenuAction.item(
                title: String(localized: "Quit NookBar", bundle: .module), keyEquivalent: "q", handler: quit)
        )
        return menu
    }

    /// Takes the item out of the menu bar, as NookBar does when it quits.
    public func remove() {
        NSStatusBar.system.removeStatusItem(item)
    }
}
