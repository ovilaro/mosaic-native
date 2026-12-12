import XCTest

@testable import Mosaic

/// The hosted policy (round 2 #3): one public HTTPS URL, the same one the App
/// Store Connect field points at.
final class PrivacyPolicyTests: XCTestCase {
    func testTheHostedPrivacyPolicyIsAPublicHTTPSURL() throws {
        let url = try XCTUnwrap(Strings.privacyPolicyURL)

        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "ovilaro.github.io")
        // `URL.path` drops the trailing slash; compare the public URL itself.
        XCTAssertEqual(
            url.absoluteString,
            "https://ovilaro.github.io/mosaic-native/privacy/"
        )
    }
}
