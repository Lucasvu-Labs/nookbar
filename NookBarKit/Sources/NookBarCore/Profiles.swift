import Foundation

/// A named arrangement of item keys, never of positions (PROF-01). Slice 5 keeps one, `Everyday`, as the saved layout;
/// slice 8 adds the rest of PROF-01: more profiles, their symbols and the lock.
public struct Profile: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var arrangement: Arrangement
    /// New items NookBar found but could not move, as without Accessibility (HIDE-07): the arrangement records them
    /// where they were, and NookBar places them once it can move items, once per session.
    public var unplaced: [ItemKey]
    /// The fields this build does not know, written back as they were (DATA-02).
    public var otherFields: [String: JSONValue]

    public init(
        id: UUID = UUID(), name: String, arrangement: Arrangement = Arrangement(), unplaced: [ItemKey] = [],
        otherFields: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.name = name
        self.arrangement = arrangement
        var seen: Set<ItemKey> = []
        self.unplaced = unplaced.filter { seen.insert($0).inserted }
        self.otherFields = otherFields
    }
}

/// What `profiles.json` holds (DATA-01): the profiles and the one in use, which is the saved layout (HIDE-19).
public struct ProfileSet: Equatable, Sendable {
    public static let schemaVersion = 1
    /// The name of the profile NookBar makes from the first reading it saves (PROF-01).
    public static let firstProfileName = "Everyday"

    public var profiles: [Profile]
    public var activeProfile: UUID?
    public var otherFields: [String: JSONValue]

    public init(profiles: [Profile], activeProfile: UUID? = nil, otherFields: [String: JSONValue] = [:]) {
        self.profiles = profiles
        self.activeProfile = activeProfile
        self.otherFields = otherFields
    }

    /// The profile in use: the one `activeProfile` names, else the first.
    public var active: Profile? {
        profiles.first { $0.id == activeProfile } ?? profiles.first
    }

    /// `self` with the profile in use changed by `change`; unchanged when there is none.
    public func updatingActive(_ change: (inout Profile) -> Void) -> ProfileSet {
        guard let active, let index = profiles.firstIndex(where: { $0.id == active.id }) else { return self }
        var copy = self
        change(&copy.profiles[index])
        return copy
    }

    /// `set` after saving a reading's arrangement (HIDE-19): the profile in use takes the zones and order of the keys
    /// `observed` holds and keeps the others at the end of their zones, and `unplaced` joins its unplaced keys; with no
    /// set yet, a new one holds `Everyday` with `observed` (PROF-01).
    public static func recording(
        _ observed: Arrangement, unplaced: [ItemKey] = [], into set: ProfileSet?, newID: UUID = UUID()
    ) -> ProfileSet {
        guard let set, set.active != nil else {
            return ProfileSet(
                profiles: [Profile(id: newID, name: firstProfileName, arrangement: observed, unplaced: unplaced)],
                activeProfile: newID, otherFields: set?.otherFields ?? [:])
        }
        return set.updatingActive { profile in
            profile.arrangement = profile.arrangement.recorded(observed)
            profile = Profile(
                id: profile.id, name: profile.name, arrangement: profile.arrangement,
                unplaced: profile.unplaced + unplaced, otherFields: profile.otherFields)
        }
    }
}

extension Profile: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, name, arrangement, unplaced
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            arrangement: try container.decodeIfPresent(Arrangement.self, forKey: .arrangement) ?? Arrangement(),
            unplaced: try container.decodeIfPresent([ItemKey].self, forKey: .unplaced) ?? [],
            otherFields: JSONValue.otherFields(in: decoder, besides: ["id", "name", "arrangement", "unplaced"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(arrangement, forKey: .arrangement)
        try container.encode(unplaced, forKey: .unplaced)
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
