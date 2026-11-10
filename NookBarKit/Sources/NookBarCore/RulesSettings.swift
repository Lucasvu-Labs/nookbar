import Foundation

/// The rules' own options in `settings.json` (RULE-08, R2 of slice 14): Check Icon Changes, off until the user turns it
/// on. Reset All Settings resets it.
public struct RulesSettings: Equatable, Sendable {
    public var checkIconChanges: Bool
    /// The fields this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(checkIconChanges: Bool = false, otherFields: [String: JSONValue] = [:]) {
        self.checkIconChanges = checkIconChanges
        self.otherFields = otherFields
    }
}

extension RulesSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case checkIconChanges
    }

    /// A missing or unreadable value reads as its default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            checkIconChanges: ((try? container.decodeIfPresent(Bool.self, forKey: .checkIconChanges)) ?? nil) ?? false,
            otherFields: JSONValue.otherFields(in: decoder, besides: ["checkIconChanges"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(checkIconChanges, forKey: .checkIconChanges)
    }
}
