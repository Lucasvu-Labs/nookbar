import CoreGraphics
import Foundation

/// Where an item lives, read from right to left in the menu bar: always shown, behind the hidden divider, or
/// behind the always-hidden divider further left.
public enum MenuBarZone: String, Codable, CaseIterable, Sendable {
    case visible
    case hidden
    case alwaysHidden
}

/// Another app's status item as found in the menu bar.
public struct MenuBarItem: Identifiable, Hashable, Sendable, Codable {
    /// Stable across launches: the owning app and the item's own name, so profiles and rules can refer to it.
    public let id: String
    public let bundleIdentifier: String
    /// The name shown in Furl: the item's accessibility title or description, else the app's name.
    public let title: String
    /// Window server window, 0 when the item was found only through Accessibility.
    public let windowID: UInt32
    public let ownerPID: Int32
    /// Position in global screen coordinates with the origin at the top left of the main display (Quartz).
    public var frame: CGRect
    /// The clock and Control Center itself: macOS does not let them move, so they stay visible.
    public let isFixed: Bool

    public init(
        id: String, bundleIdentifier: String, title: String, windowID: UInt32, ownerPID: Int32, frame: CGRect,
        isFixed: Bool = false
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.frame = frame
        self.isFixed = isFixed
    }

    /// "com.vendor.app/Name"; an app with several items gets the item's name, or its position as a last resort.
    public static func makeID(bundleIdentifier: String, name: String?, position: Int) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return "\(bundleIdentifier)/\(trimmed.isEmpty ? "#\(position)" : trimmed)"
    }
}

/// Apple's items that macOS keeps in place.
public enum FixedItems {
    /// The clock and the Control Center button cannot be dragged; Control Center's modules (Wi-Fi, Bluetooth,
    /// battery…) can. Their accessibility identifiers tell them apart; the title is the fallback.
    public static func isFixed(bundleIdentifier: String, axIdentifier: String?, title: String) -> Bool {
        if let axIdentifier {
            return axIdentifier == "com.apple.menuextra.clock" || axIdentifier == "com.apple.menuextra.controlcenter"
        }
        guard bundleIdentifier == "com.apple.controlcenter" else { return false }
        let lowered = title.lowercased()
        return lowered == "control center" || lowered == "clock"
    }
}

/// Furl's own status items, which mark where the zones begin.
public enum ControlItem: String, Codable, Sendable, CaseIterable {
    /// The Furl icon, right of the hidden zone.
    case master
    /// The divider between the visible and the hidden zone.
    case hiddenDivider
    /// The divider between the hidden and the always-hidden zone.
    case alwaysHiddenDivider

    /// The status item's autosave name, which macOS also gives its window.
    public var autosaveName: String {
        switch self {
        case .master: "FurlMaster"
        case .hiddenDivider: "FurlHiddenDivider"
        case .alwaysHiddenDivider: "FurlAlwaysHiddenDivider"
        }
    }

    /// Set on the item's button, so Accessibility finds it where window names are hidden.
    public var accessibilityIdentifier: String { "com.lucasvu-labs.nookbar.\(rawValue)" }

    /// Autosave names of every status item Furl makes, spacers, groups and widgets included.
    public static let ownNamePrefixes = [
        "FurlMaster", "FurlHiddenDivider", "FurlAlwaysHiddenDivider", "FurlSpacer-", "FurlGroup-", "FurlWidget-",
    ]
}

/// One reading of the menu bar: other apps' items, and where Furl's own items are when the scan could tell.
public struct MenuBarScan: Equatable, Sendable {
    public var items: [MenuBarItem]
    public var controls: [ControlItem: CGRect]

    public init(items: [MenuBarItem] = [], controls: [ControlItem: CGRect] = [:]) {
        self.items = items
        self.controls = controls
    }

    /// Both dividers were found, so zones can be read from positions. The Furl icon may be hidden by choice.
    public var knowsZones: Bool { controls[.hiddenDivider] != nil && controls[.alwaysHiddenDivider] != nil }

    /// Every item has an ID that survives moves. Since macOS 26 Control Center shows every app's items, and those
    /// it could not name (Accessibility tells their names) only have their position, which changes as they move.
    public var identitiesAreStable: Bool {
        !items.contains {
            $0.bundleIdentifier == "com.apple.controlcenter" && $0.id.hasPrefix("com.apple.controlcenter/#")
        }
    }
}
