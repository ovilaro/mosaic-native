import CryptoKit
import Foundation

/// Deterministic item identity (docs/data-contract.md §3).
///
/// `id = UUIDv5(MOSAIC_NAMESPACE, "<category>:<apiId>")`, so two devices that add
/// the same item offline converge on the same primary key.
public enum ItemID {
    /// Frozen forever; changing it renames every item in every collection.
    public static let namespace: UUID = {
        guard let value = UUID(uuidString: "b1e7a4c2-6f3d-4a58-9c0e-7d2b5f8a1c93") else {
            preconditionFailure("The Mosaic namespace is not a valid UUID")
        }
        return value
    }()

    public static func make(category: ItemCategory, apiId: String) -> UUID {
        uuid5(namespace: namespace, name: "\(category.rawValue):\(apiId)")
    }

    /// RFC 4122 version 5 (SHA-1), the algorithm frozen by the contract.
    public static func uuid5(namespace: UUID, name: String) -> UUID {
        var bytes = withUnsafeBytes(of: namespace.uuid) { Array($0) }
        bytes.append(contentsOf: name.utf8)

        var digest = Array(Insecure.SHA1.hash(data: Data(bytes)).prefix(16))
        digest[6] = (digest[6] & 0x0F) | 0x50 // version 5
        digest[8] = (digest[8] & 0x3F) | 0x80 // RFC 4122 variant

        let uuid = uuid_t(
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]
        )
        return UUID(uuid: uuid)
    }
}
