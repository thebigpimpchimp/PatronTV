import Foundation

/// Loosely typed JSON. Patreon's web API is undocumented, so a missing or renamed
/// field should read as nil instead of failing the whole response.
enum JSON: Decodable {
    case object([String: JSON])
    case list([JSON])
    case text(String)
    case number(Double)
    case flag(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .flag(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .text(value)
        } else if let value = try? container.decode([JSON].self) {
            self = .list(value)
        } else {
            self = .object(try container.decode([String: JSON].self))
        }
    }

    subscript(key: String) -> JSON {
        guard case .object(let fields) = self else { return .null }
        return fields[key] ?? .null
    }

    var string: String? {
        switch self {
        case .text(let value): value
        case .number(let value) where value == value.rounded() && abs(value) < 1e15: String(Int64(value))
        default: nil
        }
    }

    var double: Double? {
        switch self {
        case .number(let value): value
        case .text(let value): Double(value)
        default: nil
        }
    }

    var bool: Bool? {
        guard case .flag(let value) = self else { return nil }
        return value
    }

    /// The elements of a list. A lone object counts as a list of one, because
    /// JSON:API uses either form for a relationship.
    var items: [JSON] {
        switch self {
        case .list(let values): values
        case .object: [self]
        default: []
        }
    }

    /// Web links only.
    var url: URL? {
        guard let string, let url = URL(string: string),
              url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }
}
