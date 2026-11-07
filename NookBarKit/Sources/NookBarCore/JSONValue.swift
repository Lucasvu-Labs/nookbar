/// A JSON value NookBar keeps without reading it: a field of a data file that this build does not know, such as one a
/// newer build added, written back as it was so that running an older build never drops it (DATA-02).
public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
}

extension JSONValue: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// The fields of the object `decoder` reads whose keys are not in `known`. `schemaVersion` is the store's own key
    /// and never one of them.
    static func otherFields(in decoder: any Decoder, besides known: Set<String>) -> [String: JSONValue] {
        guard let container = try? decoder.container(keyedBy: FieldKey.self) else { return [:] }
        var fields: [String: JSONValue] = [:]
        for key in container.allKeys where !known.contains(key.stringValue) && key.stringValue != "schemaVersion" {
            if let value = try? container.decode(JSONValue.self, forKey: key) {
                fields[key.stringValue] = value
            }
        }
        return fields
    }

    /// Writes `fields` into the object `encoder` writes, beside the fields the type encodes itself.
    static func encode(_ fields: [String: JSONValue], to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: FieldKey.self)
        for (key, value) in fields {
            try container.encode(value, forKey: FieldKey(stringValue: key))
        }
    }
}

/// Any key of a JSON object.
private struct FieldKey: CodingKey {
    let stringValue: String

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    var intValue: Int? { nil }

    init?(intValue: Int) {
        nil
    }
}
