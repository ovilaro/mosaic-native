import ImageIO
import MosaicCore
import UIKit
import XCTest

@testable import Mosaic

/// Sharing (docs/ios-plan.md §9.6; parity.md row 17; QA round 2 #2): the text is
/// always a `String` item and never contains `nil`/`"null"`; the prefetched cover
/// is a second item; a missing or failing cover leaves the text share intact.
@MainActor
final class ItemShareTests: XCTestCase {
    // MARK: Text

    func testTextOmitsEmptyFragments() throws {
        let game = try DetailTestItems.game(name: "Celeste")

        // The short description is present; the summary is nil and must not be
        // rendered as an empty line, "nil" or "null".
        XCTAssertEqual(ShareFiles.text(for: game), "Celeste\n(2020)")
        XCTAssertFalse(ShareFiles.text(for: game).contains("null"))
        XCTAssertFalse(ShareFiles.text(for: game).contains("\n\n"))
        XCTAssertFalse(ShareFiles.text(for: game).hasSuffix("\n"))
    }

    func testTextIncludesTheBookLinkAndTrimsTheShortDescription() throws {
        let item = try DetailTestItems.book(name: "Dune")

        XCTAssertEqual(
            ShareFiles.text(for: item),
            """
            Dune
            Frank Herbert, (1965)
            https://openlibrary.org/works/\(DetailTestItems.bookOLID)
            """
        )
    }

    // MARK: Items

    func testAShareWithoutACoverIsTheTextItemOnly() throws {
        let item = try DetailTestItems.game(name: "Celeste")

        let items = ShareFiles.items(for: item, cover: nil)

        XCTAssertEqual(items.count, 1)
        guard case let .text(text) = try XCTUnwrap(items.first) else {
            return XCTFail("The first share item must be the text")
        }
        XCTAssertEqual(text, ShareFiles.text(for: item))
    }

    func testAShareWithACoverIsTextThenTheCover() throws {
        let item = try DetailTestItems.game(name: "Celeste")
        let cover = Data([0xFF, 0xD8, 0xFF, 0xD9])

        let items = ShareFiles.items(for: item, cover: cover)

        XCTAssertEqual(items.count, 2)
        guard case .text = items[0] else {
            return XCTFail("The text must come first so a single-item receiver takes it")
        }
        guard case let .cover(data) = items[1] else {
            return XCTFail("The second share item must be the cover")
        }
        XCTAssertEqual(data, cover)
    }

    // MARK: Image prefetch

    func testThePrefetchWritesADownsampledJPEG() async throws {
        let source = try makeJPEG(size: 1600)
        let item = try DetailTestItems.game(
            name: "Celeste",
            coverURL: "//images.example.com/t_thumb/cover.jpg"
        )
        let coverURL = try XCTUnwrap(item.display.coverURL)

        let fetched = await ShareFiles.fetchImageData(
            from: coverURL,
            images: StubImageLoader(outcome: .data(source))
        )
        let jpeg = try XCTUnwrap(fetched)
        XCTAssertEqual(jpeg.prefix(2), Data([0xFF, 0xD8]))

        let imageSource = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let properties = try XCTUnwrap(
            CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any]
        )
        let width = try XCTUnwrap(properties[kCGImagePropertyPixelWidth] as? Int)
        let height = try XCTUnwrap(properties[kCGImagePropertyPixelHeight] as? Int)
        XCTAssertLessThanOrEqual(max(width, height), ShareFiles.imageMaxPixelSize)
    }

    func testAFailedCoverDownloadBecomesTextOnly() async throws {
        let item = try DetailTestItems.game(
            name: "Celeste",
            coverURL: "//images.example.com/t_thumb/cover.jpg"
        )
        let coverURL = try XCTUnwrap(item.display.coverURL)

        let jpeg = await ShareFiles.fetchImageData(
            from: coverURL,
            images: StubImageLoader(outcome: .failure)
        )

        XCTAssertNil(jpeg, "A failed download must not produce a cover item")
        XCTAssertEqual(ShareFiles.items(for: item, cover: jpeg).count, 1)
        XCTAssertEqual(ShareFiles.text(for: item), "Celeste\n(2020)")
    }

    // MARK: Helpers

    private func makeJPEG(size: CGFloat) throws -> Data {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: size, height: size),
            format: format
        )
        let image = renderer.image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.8))
    }
}

private struct StubImageLoader: ImageLoading {
    enum Outcome: Sendable {
        case data(Data)
        case failure
    }

    let outcome: Outcome

    func data(for url: URL) async throws -> Data {
        switch outcome {
        case .data(let data):
            return data
        case .failure:
            throw DetailTestError.unimplemented
        }
    }
}
