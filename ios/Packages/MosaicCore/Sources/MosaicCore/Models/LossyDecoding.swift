import Foundation

/// Decodes arrays whose elements may be null or the wrong type. Invalid entries
/// are dropped instead of failing the whole upstream document (AGENTS.md §8:
/// mixed arrays are a known trap).
struct LossyDecodable<Element: Decodable>: Decodable {
    let value: Element?

    init(from decoder: Decoder) throws {
        value = try? Element(from: decoder)
    }
}

extension KeyedDecodingContainer {
    /// `nil` when the key is absent or null; otherwise the valid elements only.
    func decodeLossyArray<Element: Decodable>(
        _ type: Element.Type,
        forKey key: Key
    ) throws -> [Element]? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        guard let values = try? decode([LossyDecodable<Element>].self, forKey: key) else {
            return nil
        }
        return values.compactMap(\.value)
    }
}
