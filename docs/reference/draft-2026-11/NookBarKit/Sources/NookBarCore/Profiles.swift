import CoreGraphics
import Foundation

/// A saved layout: which zone each item is in, and in what order.
public struct Profile: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// SF Symbol shown next to the name.
    public var symbol: String
    public var arrangement: Arrangement
    /// A locked profile is not changed by drags in the menu bar or in Settings (PROF-06).
    public var isLocked: Bool

    public init(
        id: UUID = UUID(), name: String, symbol: String = "menubar.rectangle", arrangement: Arrangement = Arrangement(),
        isLocked: Bool = false
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.arrangement = arrangement
        self.isLocked = isLocked
    }
}

public enum ProfileError: Error, Equatable, Sendable {
    case empty
    case tooLarge
    case invalidName
    case unreadable
}

/// Profile rules that need no system access.
public enum Profiles {
    public static let maximumCount = 50
    public static let maximumImportSize = 1_000_000

    /// A new profile list holds one profile, built from the menu bar as the user arranged it.
    public static func initial(arrangement: Arrangement, name: String) -> [Profile] {
        [Profile(name: name, symbol: "laptopcomputer", arrangement: arrangement)]
    }

    /// The Clean Setup template: every item that can move goes to the always-hidden zone, for screen recordings
    /// and presentations (HIDE-15).
    public static func cleanSetup(from present: [MenuBarItem], name: String) -> Profile {
        var arrangement = Arrangement()
        for item in present.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            if item.isFixed { arrangement.visible.append(item.id) } else { arrangement.alwaysHidden.append(item.id) }
        }
        return Profile(name: name, symbol: "sparkles.tv", arrangement: arrangement)
    }

    /// Focus Mode: items outside the allowed list leave the visible zone for the hidden one; everything else
    /// keeps its place (HIDE-14).
    public static func focusArrangement(from current: Arrangement, allowed: Set<String>, fixed: Set<String>)
        -> Arrangement
    {
        var focused = current
        let leaving = current.visible.filter { !allowed.contains($0) && !fixed.contains($0) }
        focused.visible.removeAll { leaving.contains($0) }
        focused.hidden.append(contentsOf: leaving)
        return focused
    }

    public static func exportJSON(_ profiles: [Profile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(profiles)
    }

    /// Reads exported profiles, refusing empty, oversized or malformed files. Imported profiles get new IDs when
    /// they clash with existing ones, so an import never overwrites by accident.
    public static func importJSON(_ data: Data, existing: [Profile]) throws -> [Profile] {
        guard data.count <= maximumImportSize else { throw ProfileError.tooLarge }
        guard let decoded = try? JSONDecoder().decode([Profile].self, from: data) else { throw ProfileError.unreadable }
        guard !decoded.isEmpty else { throw ProfileError.empty }
        guard decoded.count + existing.count <= maximumCount else { throw ProfileError.tooLarge }
        let takenIDs = Set(existing.map(\.id))
        return try decoded.map { profile in
            let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 64 else { throw ProfileError.invalidName }
            var copy = profile
            copy.name = name
            if takenIDs.contains(copy.id) { copy.id = UUID() }
            return copy
        }
    }
}

/// An empty, fixed-width gap in the menu bar (BAR-05).
public struct MenuBarSpacer: Identifiable, Codable, Equatable, Hashable, Sendable {
    public static let widths: [Double] = [8, 16, 24, 32]

    public var id: UUID
    public var width: Double

    public init(id: UUID = UUID(), width: Double) {
        self.id = id
        self.width = width.isFinite ? Self.widths.min(by: { abs($0 - width) < abs($1 - width) }) ?? 16 : 16
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(UUID.self, forKey: .id), width: try values.decode(Double.self, forKey: .width))
    }
}

/// Several items behind one button in the menu bar; clicking it shows them in a small bar (BAR-06, BAR-07).
public struct ItemGroup: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var itemIDs: [String]

    public init(id: UUID = UUID(), name: String, symbol: String = "square.grid.2x2", itemIDs: [String] = []) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.itemIDs = itemIDs
    }

    /// The badge shows how many of the group's items are in the menu bar right now.
    public func badgeCount(present: Set<String>) -> Int {
        itemIDs.filter(present.contains).count
    }
}

/// What a custom menu bar widget does when clicked.
public enum WidgetAction: String, Codable, CaseIterable, Sendable {
    case toggleHidden
    case secondaryBar
    case quickSearch
    case focusMode
    case settings
}

/// A custom status item Furl puts in the menu bar with a symbol, optional text badge, and click action.
public struct MenuBarWidget: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var badgeText: String
    public var action: WidgetAction
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(), name: String, symbol: String = "sparkles", badgeText: String = "",
        action: WidgetAction = .quickSearch, isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.badgeText = badgeText
        self.action = action
        self.isEnabled = isEnabled
    }
}

/// Furl's own extra status items: spacers, group buttons and custom widgets, kept apart from profiles because they are Furl's.
public struct BarLayout: Codable, Equatable, Sendable {
    public var spacers: [MenuBarSpacer]
    public var groups: [ItemGroup]
    public var widgets: [MenuBarWidget]

    public init(spacers: [MenuBarSpacer] = [], groups: [ItemGroup] = [], widgets: [MenuBarWidget] = []) {
        self.spacers = spacers
        self.groups = groups
        self.widgets = widgets
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        spacers = (try? values.decodeIfPresent([MenuBarSpacer].self, forKey: .spacers)) ?? []
        groups = (try? values.decodeIfPresent([ItemGroup].self, forKey: .groups)) ?? []
        widgets = (try? values.decodeIfPresent([MenuBarWidget].self, forKey: .widgets)) ?? []
    }
}
