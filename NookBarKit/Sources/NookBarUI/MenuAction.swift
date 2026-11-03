import AppKit

/// Runs a closure for a menu item, so that menus need no target objects of their own. The item keeps it alive as its
/// `representedObject`, because `target` is weak.
final class MenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func run(_ sender: Any?) {
        handler()
    }

    static func item(title: String, keyEquivalent: String, handler: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(handler)
        let item = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: keyEquivalent)
        item.target = action
        item.representedObject = action
        return item
    }
}
