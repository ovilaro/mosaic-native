import ImageIO
import MosaicCore
import UIKit
import XCTest

@testable import Mosaic

/// Sharing (docs/ios-plan.md §9.6; parity.md row 17): text is always available
/// and never contains `nil`/`"null"`; the cover is prefetched, downsampled to a
/// JPEG before the sheet opens; a missing or failing cover leaves the text share
/// intact and never makes an export throw.
@MainActor
final class ItemShareTests: XCTestCase {
    // MARK: Text

    func testTextOmitsEmptyFragments() throws {
        let game = try DetailTestItems.game(name: "Celeste")

        // The short description is present; the summary is nil and must not be
        // rendered as an empty line, "nil" or "null".
        XCTAssertEqual(ItemShare.text(for: game), "Celeste\n(2020)")
        XCTAssertFalse(ItemShare.text(for: game).contains("null"))
        XCTAssertFalse(ItemShare.text(for: game).contains("\n\n"))
        XCTAssertFalse(ItemShare.text(for: game).hasSuffix("\n"))
    }

    func testTextIncludesTheBookLinkAndTrimsTheShortDescription() throws {
        let item = try DetailTestItems.book(name: "Dune")

        XCTAssertEqual(
            ItemShare.text(for: item),
            """
            Dune
            Frank Herbert, (1965)
            https://openlibrary.org/works/\(DetailTestItems.bookOLID)
            """
        )
    }

    func testWriteTextCreatesAReadableFile() throws {
        let item = try DetailTestItems.game(name: "Celeste")
        let share = ItemShare(item: item, imageData: Data())

        let url = try share.writeText()

        XCTAssertEqual(url.lastPathComponent, "Mosaic-Celeste.txt")
        XCTAssertEqual(
            try String(contentsOf: url, encoding: .utf8),
            ItemShare.text(for: item)
        )
    }

    func testFileNamesAreSafeAndStable() throws {
        let named = try DetailTestItems.game(name: "Dune: Part/Two")
        XCTAssertEqual(ItemShare.fileBaseName(for: named), "Mosaic-Dune-Part-Two")

        let punctuation = try DetailTestItems.game(name: "///")
        XCTAssertEqual(ItemShare.fileBaseName(for: punctuation), "Mosaic-Item")
    }

    // MARK: Image prefetch

    func testThePrefetchWritesADownsampledJPEG() async throws {
        let source = try makeJPEG(size: 1600)
        let item = try DetailTestItems.game(
            name: "Celeste",
            coverURL: "//images.example.com/t_thumb/cover.jpg"
        )
        let coverURL = try XCTUnwrap(item.display.coverURL)

        let fetched = await ItemShare.fetchImageData(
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
        XCTAssertLessThanOrEqual(max(width, height), ItemShare.imageMaxPixelSize)

        let url = try ItemShare(item: item, imageData: jpeg).writeImage()
        XCTAssertEqual(url.lastPathComponent, "Mosaic-Celeste.jpg")
        XCTAssertEqual(try Data(contentsOf: url), jpeg)
    }

    func testAFailedCoverDownloadBecomesTextOnly() async throws {
        let item = try DetailTestItems.game(
            name: "Celeste",
            coverURL: "//images.example.com/t_thumb/cover.jpg"
        )
        let coverURL = try XCTUnwrap(item.display.coverURL)

        let jpeg = await ItemShare.fetchImageData(
            from: coverURL,
            images: StubImageLoader(outcome: .failure)
        )

        XCTAssertNil(jpeg, "A failed download must not produce an image representation")
        XCTAssertEqual(ItemShare.text(for: item), "Celeste\n(2020)")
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
