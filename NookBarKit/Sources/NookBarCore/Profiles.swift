import Foundation

/// An optional menu bar style and layout mode bundled with a profile (`SPEC-FURL-2026-11-18-002` R4).
public struct ProfileAppearance: Equatable, Sendable {
    public var style: MenuBarStyle
    public var layoutMode: StyleLayoutMode

    public init(style: MenuBarStyle, layoutMode: StyleLayoutMode = .fullBar) {
        self.style = style
        self.layoutMode = layoutMode
    }
}

extension ProfileAppearance: Codable {
    private enum CodingKeys: String, CodingKey {
        case style, layoutMode
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            style: ((try? container.decodeIfPresent(MenuBarStyle.self, forKey: .style)) ?? nil) ?? .macOSLook,
            layoutMode: ((try? container.decodeIfPresent(StyleLayoutMode.self, forKey: .layoutMode)) ?? nil) ?? .fullBar
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(style, forKey: .style)
        try container.encode(layoutMode, forKey: .layoutMode)
    }
}

/// A named arrangement of item keys, never of positions (PROF-01): its name, its SF Symbol, whether it is locked, the
/// items Focus Mode keeps visible, its zones and the new items it could not place yet.
public struct Profile: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// One of `ProfileSymbol.allowed`.
    public var symbol: String
    /// A locked profile takes no arrangement from the menu bar or from Settings, and NookBar moves the bar back to it
    /// (PROF-06).
    public var locked: Bool
    /// The items Focus Mode keeps visible (HIDE-14).
    public var focusAllowlist: [ItemKey]
    public var arrangement: Arrangement
    /// New items NookBar found but could not move, as without Accessibility (HIDE-07): the arrangement records them
    /// where they were, and NookBar places them once it can move items, once per session.
    public var unplaced: [ItemKey]
    /// An optional menu bar appearance applied when this profile becomes active (`SPEC-FURL-2026-11-18-002` R4).
    public var appearance: ProfileAppearance?
    /// The fields this build does not know, written back as they were (DATA-02).
    public var otherFields: [String: JSONValue]

    public init(
        id: UUID = UUID(), name: String, symbol: String = ProfileSymbol.standard, locked: Bool = false,
        focusAllowlist: [ItemKey] = [], arrangement: Arrangement = Arrangement(), unplaced: [ItemKey] = [],
        appearance: ProfileAppearance? = nil,
        otherFields: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.name = name
        self.symbol = ProfileSymbol.isAllowed(symbol) ? symbol : ProfileSymbol.standard
        self.locked = locked
        var listed: Set<ItemKey> = []
        self.focusAllowlist = focusAllowlist.filter { listed.insert($0).inserted }
        self.arrangement = arrangement
        var seen: Set<ItemKey> = []
        self.unplaced = unplaced.filter { seen.insert($0).inserted }
        self.appearance = appearance
        self.otherFields = otherFields
    }
}

/// What `profiles.json` holds (DATA-01): the profiles and the one in use, which is the saved layout (HIDE-19), if any.
public struct ProfileSet: Equatable, Sendable {
    public static let schemaVersion = 1
    /// The name of the profile NookBar makes from the first reading it saves while no profile is in use (PROF-01).
    public static let firstProfileName = "Everyday"

    public var profiles: [Profile]
    /// The profile in use; nil, or an ID no profile has, when none is, as after an import into a Mac with none.
    public var activeProfile: UUID?
    public var otherFields: [String: JSONValue]

    public init(profiles: [Profile], activeProfile: UUID? = nil, otherFields: [String: JSONValue] = [:]) {
        self.profiles = profiles
        self.activeProfile = activeProfile
        self.otherFields = otherFields
    }

    /// The profile in use: the one `activeProfile` names, or nil.
    public var active: Profile? {
        profiles.first { $0.id == activeProfile }
    }

    public func profile(_ id: UUID) -> Profile? {
        profiles.first { $0.id == id }
    }

    /// `self` with the profile in use changed by `change`; unchanged when there is none.
    public func updatingActive(_ change: (inout Profile) -> Void) -> ProfileSet {
        guard let active else { return self }
        return updating(active.id, change)
    }

    /// `self` with the profile `id` changed by `change`; unchanged when there is none.
    public func updating(_ id: UUID, _ change: (inout Profile) -> Void) -> ProfileSet {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return self }
        var copy = self
        change(&copy.profiles[index])
        return copy
    }

    /// `set` after saving a reading's arrangement (HIDE-19): the profile in use takes the zones and order of the keys
    /// `observed` holds and keeps the others at the end of their zones, and `unplaced` joins its unplaced keys; while no
    /// profile is in use, `Everyday` joins the set with `observed` and is the one in use (PROF-01).
    public static func recording(
        _ observed: Arrangement, unplaced: [ItemKey] = [], into set: ProfileSet?, newID: UUID = UUID()
    ) -> ProfileSet {
        guard let set, set.active != nil else {
            var made = set ?? ProfileSet(profiles: [])
            // No 51st profile: with 50 and none in use, nothing is made (R1.g of slice 8).
            guard made.profiles.count < ProfileRules.mostProfiles else { return made }
            made.profiles.append(Profile(id: newID, name: firstProfileName, arrangement: observed, unplaced: unplaced))
            made.activeProfile = newID
            return made
        }
        return set.updatingActive { profile in
            profile.arrangement = profile.arrangement.recorded(observed)
            profile.unplaced = Profile(name: "", unplaced: profile.unplaced + unplaced).unplaced
        }
    }
}

extension Profile: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, name, symbol, locked, focusAllowlist, arrangement, unplaced, appearance
    }

    /// A symbol outside the list reads as the standard one, a missing lock as unlocked, and a key of the Focus Mode list
    /// that cannot be read is dropped; a key of the arrangement that cannot be read makes the file unreadable (DATA).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let listed = ((try? container.decodeIfPresent([JSONValue].self, forKey: .focusAllowlist)) ?? nil) ?? []
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            symbol: ((try? container.decodeIfPresent(String.self, forKey: .symbol)) ?? nil) ?? ProfileSymbol.standard,
            locked: ((try? container.decodeIfPresent(Bool.self, forKey: .locked)) ?? nil) ?? false,
            focusAllowlist: listed.compactMap { value in
                if case .string(let text) = value { ItemKey(text: text) } else { nil }
            },
            arrangement: try container.decodeIfPresent(Arrangement.self, forKey: .arrangement) ?? Arrangement(),
            unplaced: try container.decodeIfPresent([ItemKey].self, forKey: .unplaced) ?? [],
            appearance: (try? container.decodeIfPresent(ProfileAppearance.self, forKey: .appearance)) ?? nil,
            otherFields: JSONValue.otherFields(
                in: decoder,
                besides: [
                    "id", "name", "symbol", "locked", "focusAllowlist", "arrangement", "unplaced", "appearance",
                ]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(locked, forKey: .locked)
        try container.encode(focusAllowlist, forKey: .focusAllowlist)
        try container.encode(arrangement, forKey: .arrangement)
        try container.encode(unplaced, forKey: .unplaced)
        try container.encodeIfPresent(appearance, forKey: .appearance)
    }
}

extension ProfileSet: Codable {
    private enum CodingKeys: String, CodingKey {
        case profiles, activeProfile
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            profiles: try container.decodeIfPresent([Profile].self, forKey: .profiles) ?? [],
            activeProfile: try container.decodeIfPresent(UUID.self, forKey: .activeProfile),
            otherFields: JSONValue.otherFields(in: decoder, besides: ["profiles", "activeProfile"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(profiles, forKey: .profiles)
        try container.encodeIfPresent(activeProfile, forKey: .activeProfile)
    }
}
