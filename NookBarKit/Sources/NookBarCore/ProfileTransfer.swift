import Foundation

/// Why a file of profiles is refused, whole (PROF-04); a profile is named by its place in the file, from 1.
public enum ProfileImportError: Error, Equatable, Sendable {
    /// Larger than `ProfileTransfer.largestFile`: refused before it is read.
    case tooLarge
    /// Not UTF-8 JSON in NookBar's format.
    case unreadable
    /// A version of the format this build does not know.
    case unsupportedVersion(Int)
    /// The file holds no profile.
    case empty
    /// The profiles there would number this many, more than `ProfileRules.mostProfiles`.
    case tooMany(Int)
    case invalidName(Int)
    case invalidKey(Int)
    /// A key the profile lists twice, in two zones or in one.
    case keyInTwoZones(Int)
    case tooManyKeys(Int)
    case invalidSymbol(Int)

    /// The error in case names and numbers, for the log.
    public var logName: String {
        switch self {
        case .tooLarge: "too-large"
        case .unreadable: "unreadable"
        case .unsupportedVersion(let version): "unsupported-version \(version)"
        case .empty: "empty"
        case .tooMany(let count): "too-many \(count)"
        case .invalidName(let index): "invalid-name \(index)"
        case .invalidKey(let index): "invalid-key \(index)"
        case .keyInTwoZones(let index): "key-in-two-zones \(index)"
        case .tooManyKeys(let index): "too-many-keys \(index)"
        case .invalidSymbol(let index): "invalid-symbol \(index)"
        }
    }
}

/// Export and import of profiles as a JSON envelope (PROF-04): `{"format": "nookbar-profiles", "version": 1,
/// "profiles": [...]}`, each profile with its name, symbol, lock, Focus Mode list and arrangement, never its ID or its
/// unplaced keys, which belong to this Mac.
public enum ProfileTransfer {
    public static let format = "nookbar-profiles"
    public static let version = 1
    /// 1 MB.
    public static let largestFile = 1_048_576
    /// The name Export… offers.
    public static let fileName = "NookBar Profiles.json"

    /// The file Export… writes for `profiles`: UTF-8 JSON with sorted keys.
    public static func export(_ profiles: [Profile]) throws -> Data {
        let envelope = Envelope(
            format: format, version: version,
            profiles: profiles.map { profile in
                Exported(
                    name: profile.name, symbol: profile.symbol, locked: profile.locked,
                    focusAllowlist: profile.focusAllowlist.map(\.text),
                    arrangement: Exported.Lists(
                        visible: profile.arrangement.visible.map(\.text),
                        hidden: profile.arrangement.hidden.map(\.text),
                        alwaysHidden: profile.arrangement.alwaysHidden.map(\.text)),
                    appearance: profile.appearance)
            })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(envelope)
    }

    /// The profiles of `data`, all or none, each with an ID from `newID`, for a Mac that holds `existing` profiles
    /// already. Fields NookBar does not know are ignored, so a file can bring nothing but profiles.
    public static func profiles(
        in data: Data, existing: Int, newID: () -> UUID = { UUID() }
    ) -> Result<[Profile], ProfileImportError> {
        guard data.count <= largestFile else { return .failure(.tooLarge) }
        guard String(data: data, encoding: .utf8) != nil,
            let header = try? JSONDecoder().decode(Header.self, from: data), header.format == format
        else { return .failure(.unreadable) }
        guard header.version == version else { return .failure(.unsupportedVersion(header.version)) }
        guard let envelope = try? JSONDecoder().decode(Incoming.self, from: data) else {
            return .failure(.unreadable)
        }
        guard !envelope.profiles.isEmpty else { return .failure(.empty) }
        let total = existing + envelope.profiles.count
        guard total <= ProfileRules.mostProfiles else { return .failure(.tooMany(total)) }
        var imported: [Profile] = []
        for (offset, raw) in envelope.profiles.enumerated() {
            let index = offset + 1
            guard let name = raw.name, case .success(let kept) = ProfileRules.name(name) else {
                return .failure(.invalidName(index))
            }
            let symbol = raw.symbol ?? ProfileSymbol.standard
            guard ProfileSymbol.isAllowed(symbol) else { return .failure(.invalidSymbol(index)) }
            guard let lists = raw.arrangement else { return .failure(.unreadable) }
            let texts = [lists.visible ?? [], lists.hidden ?? [], lists.alwaysHidden ?? []]
            let allowlist = raw.focusAllowlist ?? []
            guard texts.joined().count <= ProfileRules.mostKeys, allowlist.count <= ProfileRules.mostKeys else {
                return .failure(.tooManyKeys(index))
            }
            let zones = texts.map { $0.map(ItemKey.init(text:)) }
            let listed = allowlist.map(ItemKey.init(text:))
            guard zones.allSatisfy({ $0.allSatisfy { $0 != nil } }), listed.allSatisfy({ $0 != nil }) else {
                return .failure(.invalidKey(index))
            }
            let keys = zones.map { $0.compactMap { $0 } }
            guard Set(keys.joined()).count == keys.joined().count else { return .failure(.keyInTwoZones(index)) }
            imported.append(
                Profile(
                    id: newID(), name: kept, symbol: symbol, locked: raw.locked ?? false,
                    focusAllowlist: listed.compactMap { $0 },
                    arrangement: Arrangement(visible: keys[0], hidden: keys[1], alwaysHidden: keys[2]),
                    appearance: raw.appearance))
        }
        return .success(imported)
    }

    private struct Envelope: Encodable {
        var format: String
        var version: Int
        var profiles: [Exported]
    }

    private struct Exported: Encodable {
        struct Lists: Encodable {
            var visible: [String]
            var hidden: [String]
            var alwaysHidden: [String]
        }

        var name: String
        var symbol: String
        var locked: Bool
        var focusAllowlist: [String]
        var arrangement: Lists
        var appearance: ProfileAppearance?
    }

    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    /// What Import… reads, every field optional so that each check can say what is wrong; other fields are ignored.
    private struct Incoming: Decodable {
        struct Lists: Decodable {
            var visible: [String]?
            var hidden: [String]?
            var alwaysHidden: [String]?
        }

        struct Raw: Decodable {
            var name: String?
            var symbol: String?
            var locked: Bool?
            var focusAllowlist: [String]?
            var arrangement: Lists?
            var appearance: ProfileAppearance?
        }

        var profiles: [Raw]
    }
}
