import Foundation

/// The items macOS does not let move (HIDE-12): MenuBarAgent's system items on macOS 27, and on macOS 26 the clock and
/// Control Center, which Control Center or SystemUIServer list with these Accessibility identifiers. Siri is not one:
/// S0 did not show that it cannot move.
public enum LockedItems {
    public static let identifiers: Set<String> = ["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"]
    public static let bundles: Set<String> = ["com.apple.controlcenter", "com.apple.systemuiserver"]

    /// Whether this process runs on macOS 26, where Control Center and SystemUIServer items follow macOS 26's naming and
    /// lock rules (R4 of SPEC-FURL-2026-11-28-001); macOS 27 and later keep the earlier rules (ADR-FURL-2026-11-28-001).
    public static let macOS26Rules = ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27

    /// Whether NookBar never plans a move for the item and Settings shows a lock beside it.
    public static func isLocked(_ identity: ItemIdentity, macOS26: Bool = macOS26Rules) -> Bool {
        switch identity {
        case .system: true
        case .stable(let key):
            bundles.contains(key.bundleIdentifier)
                && (key.name.map(identifiers.contains) == true
                    // macOS 26: Control Center's only item with no identifier, named by the bundle alone (R4).
                    || (macOS26 && key.bundleIdentifier == "com.apple.controlcenter" && key.name == nil))
        case .own, .temporary: false
        }
    }
}
