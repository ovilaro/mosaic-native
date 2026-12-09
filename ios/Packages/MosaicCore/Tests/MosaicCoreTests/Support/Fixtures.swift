import Foundation

@testable import MosaicCore

/// Reads the one fixture set the contract owns. Tests walk up from this file to the
/// repository root and read `shared/fixtures` directly — never a copy, so iOS and
/// Android execute the same bytes.
enum Fixtures {
    static let root: URL = {
        var directory = URL(filePath: #filePath).deletingLastPathComponent()
        for _ in 0..<12 {
            let candidate = directory.appending(path: "shared/fixtures")
            if FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
                return candidate
            }
            directory.deleteLastPathComponent()
        }
        preconditionFailure("Could not find shared/fixtures from \(#filePath)")
    }()

    static func data(_ relativePath: String) throws -> Data {
        try Data(contentsOf: root.appending(path: relativePath))
    }

    static func json(_ relativePath: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data(relativePath))
    }
}
