/// The items macOS does not let move (HIDE-12): MenuBarAgent's system items on macOS 27, and on macOS 26 the clock and
/// Control Center, which Control Center or SystemUIServer list with these Accessibility identifiers. Siri is not one:
/// S0 did not show that it cannot move.
public enum LockedItems {
    public static let identifiers: Set<String> = ["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"]
    public static let bundles: Set<String> = ["com.apple.controlcenter", "com.apple.systemuiserver"]

    /// Whether NookBar never plans a move for the item and Settings shows a lock beside it.
    public static func isLocked(_ identity: ItemIdentity) -> Bool {
        switch identity {
        case .system: true
        case .stable(let key): bundles.contains(key.bundleIdentifier) && key.name.map(identifiers.contains) == true
        case .own, .temporary: false
        }
    }
}
