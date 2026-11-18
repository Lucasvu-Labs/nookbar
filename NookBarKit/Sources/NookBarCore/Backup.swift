import Foundation

/// A complete sanitized snapshot of NookBar's user configuration (`SPEC-FURL-2026-11-18-003` R5).
public struct BackupSnapshot: Equatable, Sendable {
    public var settings: NookBarSettings
    public var profiles: ProfileSet
    public var ownItems: OwnItems
    public var rules: RuleSet

    public init(
        settings: NookBarSettings = .defaults, profiles: ProfileSet = ProfileSet(profiles: []),
        ownItems: OwnItems = OwnItems(), rules: RuleSet = RuleSet()
    ) {
        self.settings = settings
        self.profiles = profiles
        self.ownItems = ownItems
        self.rules = rules
    }
}

/// Why a backup file is refused whole (`SPEC-FURL-2026-11-18-003` R5).
public enum BackupImportError: Error, Equatable, Sendable {
    case tooLarge
    case unreadable
    case unsupportedVersion(Int)
    case tooManyProfiles(Int)
    case invalidProfile(ProfileImportError)
    case tooManyRules(Int)

    public var logName: String {
        switch self {
        case .tooLarge: "too-large"
        case .unreadable: "unreadable"
        case .unsupportedVersion(let version): "unsupported-version \(version)"
        case .tooManyProfiles(let count): "too-many-profiles \(count)"
        case .invalidProfile(let error): "invalid-profile \(error.logName)"
        case .tooManyRules(let count): "too-many-rules \(count)"
        }
    }
}

/// Full configuration backup and restore (`SPEC-FURL-2026-11-18-003` R5, `ADR-FURL-2026-10-22-005`): strips all HMAC
/// command approvals (`holding(nil)`), machine state (`welcome`, `permissions`, `layoutUnsettled`, `ProfileState`),
/// `unplaced` keys and `keptAsWritten` on both export and decode.
public enum NookBarBackup {
    public static let format = "nookbar-backup"
    public static let version = 1
    /// 2 MB.
    public static let largestFile = 2_097_152
    public static let mostOwnItemsPerKind = 64
    public static let fileName = "NookBar Backup.json"

    public static func export(_ snapshot: BackupSnapshot) throws -> Data {
        let sanitized = sanitize(snapshot)
        let envelope = Envelope(
            format: format,
            version: version,
            settings: sanitized.settings,
            profiles: ExportedProfileSet(
                activeProfile: sanitized.profiles.activeProfile,
                profiles: sanitized.profiles.profiles.map { profile in
                    ExportedProfile(
                        id: profile.id,
                        name: profile.name,
                        symbol: profile.symbol,
                        locked: profile.locked,
                        focusAllowlist: profile.focusAllowlist.map(\.text),
                        arrangement: ExportedProfile.Lists(
                            visible: profile.arrangement.visible.map(\.text),
                            hidden: profile.arrangement.hidden.map(\.text),
                            alwaysHidden: profile.arrangement.alwaysHidden.map(\.text)),
                        appearance: profile.appearance)
                }),
            ownItems: sanitized.ownItems,
            rules: sanitized.rules)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(envelope)
    }

    public static func read(_ data: Data) -> Result<BackupSnapshot, BackupImportError> {
        guard data.count <= largestFile else { return .failure(.tooLarge) }
        guard String(data: data, encoding: .utf8) != nil,
            let header = try? JSONDecoder().decode(Header.self, from: data), header.format == format
        else { return .failure(.unreadable) }
        // Only a larger version comes from a newer NookBar; version 1 is the first format, so a smaller one is
        // unreadable (SPEC-FURL-2026-11-18-008 R3).
        guard header.version <= version else { return .failure(.unsupportedVersion(header.version)) }
        guard header.version == version else { return .failure(.unreadable) }
        guard let incoming = try? JSONDecoder().decode(Incoming.self, from: data) else {
            return .failure(.unreadable)
        }

        let rawProfiles = incoming.profiles.profiles ?? []
        guard rawProfiles.count <= ProfileRules.mostProfiles else {
            return .failure(.tooManyProfiles(rawProfiles.count))
        }
        var importedProfiles: [Profile] = []
        var profileIDs: Set<UUID> = []
        for (offset, raw) in rawProfiles.enumerated() {
            let index = offset + 1
            let id = raw.id ?? UUID()
            guard profileIDs.insert(id).inserted else { return .failure(.unreadable) }
            guard let rawName = raw.name, case .success(let keptName) = ProfileRules.name(rawName) else {
                return .failure(.invalidProfile(.invalidName(index)))
            }
            let symbol = raw.symbol ?? ProfileSymbol.standard
            guard ProfileSymbol.isAllowed(symbol) else {
                return .failure(.invalidProfile(.invalidSymbol(index)))
            }
            guard let lists = raw.arrangement else { return .failure(.unreadable) }
            let texts = [lists.visible ?? [], lists.hidden ?? [], lists.alwaysHidden ?? []]
            let allowlist = raw.focusAllowlist ?? []
            guard texts.joined().count <= ProfileRules.mostKeys, allowlist.count <= ProfileRules.mostKeys else {
                return .failure(.invalidProfile(.tooManyKeys(index)))
            }
            let zones = texts.map { $0.map(ItemKey.init(text:)) }
            let listed = allowlist.map(ItemKey.init(text:))
            guard zones.allSatisfy({ $0.allSatisfy { $0 != nil } }), listed.allSatisfy({ $0 != nil }) else {
                return .failure(.invalidProfile(.invalidKey(index)))
            }
            let keys = zones.map { $0.compactMap { $0 } }
            guard Set(keys.joined()).count == keys.joined().count else {
                return .failure(.invalidProfile(.keyInTwoZones(index)))
            }
            importedProfiles.append(
                Profile(
                    id: id, name: keptName, symbol: symbol, locked: raw.locked ?? false,
                    focusAllowlist: listed.compactMap { $0 },
                    arrangement: Arrangement(visible: keys[0], hidden: keys[1], alwaysHidden: keys[2]),
                    appearance: raw.appearance))
        }
        let activeProfile = incoming.profiles.activeProfile.flatMap { profileIDs.contains($0) ? $0 : nil }

        let rawRules = incoming.rules.rules ?? []
        guard rawRules.count <= RuleLimits.rules else {
            return .failure(.tooManyRules(rawRules.count))
        }
        var importedRules: [Rule] = []
        var ruleIDs: Set<UUID> = []
        for var rule in rawRules {
            guard ruleIDs.insert(rule.id).inserted else { return .failure(.unreadable) }
            rule = rule.clamped()
            rule.trigger = rule.trigger.holding(nil)
            importedRules.append(rule)
        }

        let own = incoming.ownItems
        guard own.spacers.count <= mostOwnItemsPerKind,
            own.groups.count <= mostOwnItemsPerKind,
            own.widgets.count <= mostOwnItemsPerKind
        else {
            return .failure(.unreadable)
        }
        var ownIDs: Set<UUID> = []
        for spacer in own.spacers {
            guard ownIDs.insert(spacer.id).inserted else { return .failure(.unreadable) }
        }
        var groupedKeys: Set<ItemKey> = []
        for group in own.groups {
            guard ownIDs.insert(group.id).inserted,
                group.members.count <= ProfileRules.mostKeys
            else {
                return .failure(.unreadable)
            }
            for member in group.members {
                guard !member.key.isOwnItem,
                    groupedKeys.insert(member.key).inserted
                else {
                    return .failure(.unreadable)
                }
            }
        }
        for widget in own.widgets {
            guard ownIDs.insert(widget.id).inserted else { return .failure(.unreadable) }
        }

        let snapshot = sanitize(
            BackupSnapshot(
                settings: incoming.settings,
                profiles: ProfileSet(profiles: importedProfiles, activeProfile: activeProfile),
                ownItems: incoming.ownItems,
                rules: RuleSet(rules: importedRules, keptAsWritten: [])))
        return .success(snapshot)
    }

    private static func sanitize(_ snapshot: BackupSnapshot) -> BackupSnapshot {
        var settings = snapshot.settings
        settings.welcome = WelcomeState()
        settings.permissions = PermissionHistory()
        settings.layoutUnsettled = false
        settings.profiles = ProfileState()
        settings.otherFields = [:]

        let profiles = ProfileSet(
            profiles: snapshot.profiles.profiles.map { profile in
                Profile(
                    id: profile.id, name: profile.name, symbol: profile.symbol, locked: profile.locked,
                    focusAllowlist: profile.focusAllowlist, arrangement: profile.arrangement, unplaced: [],
                    appearance: profile.appearance)
            },
            activeProfile: snapshot.profiles.activeProfile)

        let ownItems = OwnItems(
            spacers: snapshot.ownItems.spacers.map { Spacer(id: $0.id, width: $0.width, style: $0.style) },
            groups: snapshot.ownItems.groups.map {
                ItemGroup(
                    id: $0.id, name: $0.name, symbol: $0.symbol, showsName: $0.showsName, showsBadge: $0.showsBadge,
                    opensOnHover: $0.opensOnHover, customOrder: $0.customOrder,
                    members: $0.members.map { GroupMember(key: $0.key, previousZone: $0.previousZone) })
            },
            widgets: snapshot.ownItems.widgets.map {
                Widget(id: $0.id, symbol: $0.symbol, badge: $0.badge, action: $0.action, isEnabled: $0.isEnabled)
            })

        let rules = RuleSet(
            rules: snapshot.rules.rules.map { raw in
                var rule = raw.clamped()
                rule.trigger = rule.trigger.holding(nil)
                return rule
            },
            keptAsWritten: [])

        return BackupSnapshot(settings: settings, profiles: profiles, ownItems: ownItems, rules: rules)
    }

    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    private struct ExportedProfile: Encodable {
        struct Lists: Encodable {
            var visible: [String]
            var hidden: [String]
            var alwaysHidden: [String]
        }

        var id: UUID
        var name: String
        var symbol: String
        var locked: Bool
        var focusAllowlist: [String]
        var arrangement: Lists
        var appearance: ProfileAppearance?
    }

    private struct ExportedProfileSet: Encodable {
        var activeProfile: UUID?
        var profiles: [ExportedProfile]
    }

    private struct Envelope: Encodable {
        var format: String
        var version: Int
        var settings: NookBarSettings
        var profiles: ExportedProfileSet
        var ownItems: OwnItems
        var rules: RuleSet
    }

    private struct Incoming: Decodable {
        struct RawProfiles: Decodable {
            struct RawProfile: Decodable {
                struct Lists: Decodable {
                    var visible: [String]?
                    var hidden: [String]?
                    var alwaysHidden: [String]?
                }

                var id: UUID?
                var name: String?
                var symbol: String?
                var locked: Bool?
                var focusAllowlist: [String]?
                var arrangement: Lists?
                var appearance: ProfileAppearance?
            }

            var activeProfile: UUID?
            var profiles: [RawProfile]?
        }

        struct RawRules: Decodable {
            var rules: [Rule]?
        }

        var settings: NookBarSettings
        var profiles: RawProfiles
        var ownItems: OwnItems
        var rules: RawRules
    }
}
