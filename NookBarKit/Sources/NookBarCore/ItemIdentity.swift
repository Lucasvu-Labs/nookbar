import Foundation

/// What Accessibility reports for one status item, as a scan reads it (HIDE-18). It holds no process ID and no window
/// owner: since macOS 26 Control Center owns every status item window, and on macOS 27 the Window Server draws the bar
/// (ADR-FURL-2026-11-28-001).
public struct ItemReading: Equatable, Sendable {
    /// The bundle identifier of the app whose Accessibility lists the item, when macOS reports one.
    public var bundleIdentifier: String?
    public var identifier: String?
    public var title: String?
    public var description: String?
    /// Where the item is, in screen coordinates. It places the item; it never names it.
    public var frame: ScreenRect

    public init(
        bundleIdentifier: String?,
        identifier: String? = nil,
        title: String? = nil,
        description: String? = nil,
        frame: ScreenRect = .zero
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.identifier = identifier
        self.title = title
        self.description = description
        self.frame = frame
    }
}

/// A name for another app's item that survives moves and launches: layouts, profiles, rules, shortcuts and search keep
/// only these (HIDE-18, INV3). Its text is `<bundle>/<name>`, or the bundle alone when that app shows one item.
public struct ItemKey: Hashable, Sendable, CustomStringConvertible {
    /// The longest key text, so that PROF-04's import accepts every key NookBar makes.
    public static let maximumLength = 256

    public let bundleIdentifier: String
    /// The item's name within its app, or nil when the bundle alone names the app's only item.
    public let name: String?

    /// Nil when the bundle is empty or holds a `/`, a part holds a control, format or line or paragraph separator
    /// character, or the text would be longer than `maximumLength`.
    public init?(bundleIdentifier: String, name: String? = nil) {
        guard !bundleIdentifier.isEmpty, !bundleIdentifier.contains("/"), Self.isClean(bundleIdentifier) else {
            return nil
        }
        if let name, name.isEmpty || !Self.isClean(name) {
            return nil
        }
        guard bundleIdentifier.count + (name.map { $0.count + 1 } ?? 0) <= Self.maximumLength else { return nil }
        self.bundleIdentifier = bundleIdentifier
        self.name = name
    }

    /// Reads the text form, splitting at the first `/`: a bundle identifier never holds one.
    public init?(text: String) {
        guard let slash = text.firstIndex(of: "/") else {
            self.init(bundleIdentifier: text)
            return
        }
        self.init(bundleIdentifier: String(text[..<slash]), name: String(text[text.index(after: slash)...]))
    }

    public var text: String {
        name.map { "\(bundleIdentifier)/\($0)" } ?? bundleIdentifier
    }

    public var description: String { text }

    private init(uncheckedBundleIdentifier: String, name: String?) {
        self.bundleIdentifier = uncheckedBundleIdentifier
        self.name = name
    }

    public static let ownBundleIdentifier = "com.lucasvu-labs.nookbar"

    public static func ownItem(_ kind: OwnItemKind, id: UUID) -> ItemKey {
        ItemKey(uncheckedBundleIdentifier: ownBundleIdentifier, name: "\(kind.rawValue).\(id.uuidString)")
    }

    public var ownItem: (kind: OwnItemKind, id: UUID)? {
        guard bundleIdentifier == Self.ownBundleIdentifier, let name, let dot = name.firstIndex(of: "."),
            let kind = OwnItemKind(rawValue: String(name[..<dot])),
            let id = UUID(uuidString: String(name[name.index(after: dot)...]))
        else { return nil }
        return (kind, id)
    }

    public var isOwnItem: Bool {
        ownItem != nil
    }

    /// A name as a key holds it: in Unicode NFC, with format characters dropped, control characters, line and
    /// paragraph separators and runs of white space as one space, trimmed, and cut so that the key keeps to
    /// `maximumLength`; nil when nothing is left.
    static func name(from raw: String?, bundleIdentifier: String) -> String? {
        guard let raw else { return nil }
        var scalars = String.UnicodeScalarView()
        var afterSpace = true
        for scalar in raw.precomposedStringWithCanonicalMapping.unicodeScalars {
            let category = scalar.properties.generalCategory
            if category == .format {
                continue
            }
            if scalar.properties.isWhitespace || [.control, .lineSeparator, .paragraphSeparator].contains(category) {
                if !afterSpace {
                    scalars.append(" ")
                }
                afterSpace = true
            } else {
                scalars.append(scalar)
                afterSpace = false
            }
        }
        let room = maximumLength - bundleIdentifier.count - 1
        var name = String(scalars)
        if name.count > room {
            name = String(name.prefix(max(room, 0)))
        }
        while name.last == " " {
            name.removeLast()
        }
        return name.isEmpty ? nil : name
    }

    /// Whether `text` holds no control, format, line separator or paragraph separator character.
    private static func isClean(_ text: String) -> Bool {
        !text.unicodeScalars.contains { scalar in
            [.control, .format, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory)
        }
    }
}

extension ItemKey: Codable {
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let key = ItemKey(text: text) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "not an item key"))
        }
        self = key
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

/// A key for an item known only by its position. It is deliberately not `Codable`: a position changes whenever items
/// move, so nothing may save it (ADR-FURL-2026-11-28-001).
public struct TemporaryItemKey: Hashable, Sendable {
    public let bundleIdentifier: String?
    /// The item's place among the items of its reading, from 0.
    public let position: Int

    public init(bundleIdentifier: String?, position: Int) {
        self.bundleIdentifier = bundleIdentifier
        self.position = position
    }
}

/// The one identity of a status item (HIDE-18), never derived from a process or a window owner.
public enum ItemIdentity: Hashable, Sendable {
    /// One of NookBar's own items, by the identifier NookBar set on it.
    case own(String)
    /// Another app's item, by a key that survives moves and launches.
    case stable(ItemKey)
    /// One of MenuBarAgent's items (the clock, Control Center, Now Playing, the privacy indicators): never arranged,
    /// moved or saved, and never in the way of saving. `position` is its place among the reading's items.
    case system(position: Int)
    /// An item known only by its position.
    case temporary(TemporaryItemKey)

    /// The prefix of the identifiers NookBar sets on its own items.
    public static let ownIdentifierPrefix = "com.lucasvu-labs.nookbar."
    /// The process that hosts macOS's own menu bar items on macOS 27, whose items Accessibility leaves unnamed.
    public static let systemHostBundleIdentifier = "com.apple.MenuBarAgent"

    /// The key a layout, profile, rule or shortcut may save, or nil.
    public var stableKey: ItemKey? {
        if case .stable(let key) = self { key } else { nil }
    }

    /// The key an `Arrangement` tracks (`stableKey` for unlocked third-party items, `ItemKey.ownItem` for user spacers,
    /// groups, and widgets, nil for `ControlItem`, `.system`, locked, and `.temporary`).
    public var arrangementKey: ItemKey? {
        switch self {
        case .stable(let key):
            return LockedItems.isLocked(self) ? nil : key
        case .own(let identifier):
            guard let (kind, id) = OwnItemKind.parse(identifier: identifier) else { return nil }
            return ItemKey.ownItem(kind, id: id)
        case .system, .temporary:
            return nil
        }
    }

    /// The identities of a reading's items, in the reading's order. An app that lists one item is named by its
    /// identifier or else its bundle alone; an app that lists several by identifier, then description, then title; a
    /// name two of its items share names neither (ADR-FURL-2026-11-28-001). With `macOS26`, Control Center's and
    /// SystemUIServer's items past their only one are named by identifier alone, and one without a name of its own is
    /// a locked `.system` item (R4 of SPEC-FURL-2026-11-28-001).
    public static func identities(
        of readings: [ItemReading], macOS26: Bool = LockedItems.macOS26Rules
    ) -> [ItemIdentity] {
        var itemsPerApp: [String: Int] = [:]
        for reading in readings where ownIdentifier(of: reading) == nil {
            if let bundle = bundle(of: reading), bundle != systemHostBundleIdentifier {
                itemsPerApp[bundle, default: 0] += 1
            }
        }
        let named = readings.enumerated().map { position, reading in
            identity(of: reading, at: position, appItems: itemsPerApp, macOS26: macOS26)
        }
        var uses: [ItemKey: Int] = [:]
        for case .stable(let key) in named {
            uses[key, default: 0] += 1
        }
        return named.enumerated().map { position, identity in
            guard case .stable(let key) = identity, uses[key, default: 0] > 1 else { return identity }
            // macOS 26: an identifier Control Center or SystemUIServer gives two items names neither, and NookBar never
            // moves an item it knows only by its position there (R4 of SPEC-FURL-2026-11-28-001).
            if macOS26, LockedItems.bundles.contains(key.bundleIdentifier) {
                return .system(position: position)
            }
            return .temporary(TemporaryItemKey(bundleIdentifier: key.bundleIdentifier, position: position))
        }
    }

    private static func identity(
        of reading: ItemReading, at position: Int, appItems: [String: Int], macOS26: Bool
    ) -> ItemIdentity {
        if let own = ownIdentifier(of: reading) {
            return .own(own)
        }
        guard let bundle = bundle(of: reading) else {
            return .temporary(TemporaryItemKey(bundleIdentifier: nil, position: position))
        }
        if bundle == systemHostBundleIdentifier {
            return .system(position: position)
        }
        let identifier = ItemKey.name(from: reading.identifier, bundleIdentifier: bundle)
        let name: String?
        if appItems[bundle] == 1 {
            // The app's only item: its title and description may change, so the bundle alone names it.
            name = identifier
        } else if macOS26, LockedItems.bundles.contains(bundle) {
            // macOS 26: Control Center and SystemUIServer items are named by their identifier alone, since their titles
            // and descriptions are localized or change with the item's state; one without is known only by its
            // position, and locked (R4 of SPEC-FURL-2026-11-28-001).
            guard let identifier else { return .system(position: position) }
            name = identifier
        } else {
            name =
                identifier ?? ItemKey.name(from: reading.description, bundleIdentifier: bundle)
                ?? ItemKey.name(from: reading.title, bundleIdentifier: bundle)
            guard name != nil else { return .temporary(TemporaryItemKey(bundleIdentifier: bundle, position: position)) }
        }
        guard let key = ItemKey(bundleIdentifier: bundle, name: name) else {
            return .temporary(TemporaryItemKey(bundleIdentifier: bundle, position: position))
        }
        return .stable(key)
    }

    private static func ownIdentifier(of reading: ItemReading) -> String? {
        guard let identifier = reading.identifier?.trimmingCharacters(in: .whitespaces),
            identifier.hasPrefix(ownIdentifierPrefix)
        else { return nil }
        return identifier
    }

    private static func bundle(of reading: ItemReading) -> String? {
        guard let bundle = reading.bundleIdentifier?.trimmingCharacters(in: .whitespaces), !bundle.isEmpty else {
            return nil
        }
        return bundle
    }
}
