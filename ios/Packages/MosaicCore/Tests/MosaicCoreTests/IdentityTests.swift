import Foundation
import Testing

@testable import MosaicCore

@Suite("Identity")
struct IdentityTests {
    @Test("the frozen namespace is reproduced")
    func namespace() throws {
        let fixture = try Fixtures.json("identity.json")
        #expect(ItemID.namespace.uuidString.lowercased() == fixture["namespace"]?.stringValue)
    }

    @Test("every shared UUIDv5 vector reproduces")
    func vectors() throws {
        let fixture = try Fixtures.json("identity.json")
        let vectors = try #require(fixture["vectors"]?.arrayValue)

        #expect(vectors.count == 4)
        for vector in vectors {
            let categoryRaw = try #require(vector["category"]?.stringValue)
            let category = try #require(ItemCategory(rawValue: categoryRaw))
            let apiId = try #require(vector["apiId"]?.stringValue)
            let expected = try #require(vector["id"]?.stringValue)

            #expect(
                ItemID.make(category: category, apiId: apiId).uuidString.lowercased() == expected,
                "\(categoryRaw):\(apiId)"
            )
        }
    }
}
