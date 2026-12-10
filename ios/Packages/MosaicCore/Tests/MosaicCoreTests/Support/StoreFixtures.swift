import Foundation

@testable import MosaicCore

/// Payloads borrowed from the shared merge vectors so store tests exercise the
/// same documents as the contract, not hand-built lookalikes.
enum StoreFixtures {
    enum Side {
        case local
        case remote
    }

    enum MissingRow: Error {
        case row(String, Int)
    }

    static func payload(
        _ fixture: String,
        side: Side = .local,
        index: Int = 0
    ) throws -> ItemPayload {
        let json = try Fixtures.json("merge/\(fixture).json")
        let rows = side == .local ? json["local"]?.arrayValue : json["remote"]?.arrayValue
        guard let rows, rows.indices.contains(index), let payload = rows[index]["payload"] else {
            throw MissingRow.row(fixture, index)
        }
        return ItemPayload(raw: payload)
    }

    static func game1234() throws -> ItemPayload {
        try payload("case-01-add-both-sides")
    }

    static func game1029() throws -> ItemPayload {
        try payload("case-01-add-both-sides", side: .remote)
    }

    static func dune() throws -> ItemPayload {
        try payload("case-05-payload-fill")
    }

    /// The same Dune item with work and edition filled in, as detail arrival stores it.
    static func duneDetail() throws -> ItemPayload {
        try payload("case-05-payload-fill", side: .remote)
    }

    static func lordOfTheRings() throws -> ItemPayload {
        try payload("case-06-deterministic-order")
    }
}
